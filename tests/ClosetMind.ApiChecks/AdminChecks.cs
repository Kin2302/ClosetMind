using System.Net;
using System.Net.Http.Headers;
using System.Net.Http.Json;
using System.Security.Cryptography;
using System.Text.Json;
using Microsoft.IdentityModel.JsonWebTokens;
using Microsoft.IdentityModel.Tokens;

internal static class AdminChecks
{
    internal static void Add(List<(string Name, Func<Task> Run)> tests)
    {
        tests.Add(("admin overview fails closed with 403 when auth is disabled", async () =>
        {
            using var app = new ApiFactory
            {
                RequireAuth = false,
                AdminAllowedEmails = ["admin@closetmind.test"]
            };
            using var client = app.CreateClient();
            using var response = await client.GetAsync("/api/admin/overview");
            Expect(response.StatusCode == HttpStatusCode.Forbidden, $"Expected 403, got {response.StatusCode}");
        }));

        tests.Add(("admin overview rejects unauthenticated requests with 401 when auth is enabled", async () =>
        {
            using var rsa = RSA.Create(2048);
            using var app = new ApiFactory
            {
                RequireAuth = true,
                SigningKey = new RsaSecurityKey(rsa) { KeyId = "k1" },
                AdminAllowedEmails = ["admin@closetmind.test"]
            };
            using var client = app.CreateClient();
            using var response = await client.GetAsync("/api/admin/overview");
            Expect(response.StatusCode == HttpStatusCode.Unauthorized, $"Expected 401, got {response.StatusCode}");
        }));

        tests.Add(("admin overview fails closed with 403 when allowlists are empty", async () =>
        {
            using var rsa = RSA.Create(2048);
            var key = new RsaSecurityKey(rsa) { KeyId = "k1" };
            using var app = new ApiFactory
            {
                RequireAuth = true,
                SigningKey = key
            };
            using var client = app.CreateClient();
            client.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue(
                "Bearer", MintJwt(key, uid: "admin-uid", email: "admin@closetmind.test", emailVerified: true));
            using var response = await client.GetAsync("/api/admin/overview");
            Expect(response.StatusCode == HttpStatusCode.Forbidden, $"Expected 403, got {response.StatusCode}");
        }));

        tests.Add(("admin overview rejects non-admin user with 403", async () =>
        {
            using var rsa = RSA.Create(2048);
            var key = new RsaSecurityKey(rsa) { KeyId = "k1" };
            using var app = new ApiFactory
            {
                RequireAuth = true,
                SigningKey = key,
                AdminAllowedEmails = ["admin@closetmind.test"],
                AdminAllowedUids = ["uid-admin"]
            };
            using var client = app.CreateClient();
            client.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue(
                "Bearer", MintJwt(key, uid: "uid-guest", email: "guest@example.com", emailVerified: true));
            using var response = await client.GetAsync("/api/admin/overview");
            Expect(response.StatusCode == HttpStatusCode.Forbidden, $"Expected 403, got {response.StatusCode}");
        }));

        foreach (var verified in new bool?[] { false, null })
        {
            tests.Add(($"admin overview rejects unverified email ({verified?.ToString() ?? "omitted"}) with 403", async () =>
            {
                using var rsa = RSA.Create(2048);
                var key = new RsaSecurityKey(rsa) { KeyId = "k1" };
                using var app = new ApiFactory
                {
                    RequireAuth = true,
                    SigningKey = key,
                    AdminAllowedEmails = ["admin@closetmind.test"]
                };
                using var client = app.CreateClient();
                client.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue(
                    "Bearer", MintJwt(key, uid: "uid-1", email: "admin@closetmind.test", emailVerified: verified));
                using var response = await client.GetAsync("/api/admin/overview");
                Expect(response.StatusCode == HttpStatusCode.Forbidden, $"Expected 403, got {response.StatusCode}");
            }));
        }

        tests.Add(("admin overview allows verified email (case-insensitive) and allowed uid with no-store", async () =>
        {
            using var rsa = RSA.Create(2048);
            var key = new RsaSecurityKey(rsa) { KeyId = "k1" };
            using var app = new ApiFactory
            {
                RequireAuth = true,
                SigningKey = key,
                AdminAllowedEmails = ["admin@closetmind.test"],
                AdminAllowedUids = ["uid-super"]
            };

            using var emailClient = app.CreateClient();
            emailClient.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue(
                "Bearer", MintJwt(key, uid: "uid-email", email: "ADMIN@closetmind.test", emailVerified: true));
            using var emailResp = await emailClient.GetAsync("/api/admin/overview");
            Expect(emailResp.StatusCode == HttpStatusCode.OK, $"Expected 200 for verified email, got {emailResp.StatusCode}");
            Expect(emailResp.Headers.CacheControl?.NoStore == true, "Expected Cache-Control: no-store");

            using var uidClient = app.CreateClient();
            uidClient.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue(
                "Bearer", MintJwt(key, uid: "uid-super", email: null, emailVerified: false));
            using var uidResp = await uidClient.GetAsync("/api/admin/overview");
            Expect(uidResp.StatusCode == HttpStatusCode.OK, $"Expected 200 for allowed uid, got {uidResp.StatusCode}");
        }));

        tests.Add(("admin overview records llm fallback, passive provider health, and hourly bucket", async () =>
        {
            var clock = new TestTimeProvider(new DateTimeOffset(2026, 12, 5, 14, 20, 0, TimeSpan.Zero));
            using var rsa = RSA.Create(2048);
            var key = new RsaSecurityKey(rsa) { KeyId = "k1" };
            using var app = new ApiFactory
            {
                Time = clock,
                RequireAuth = true,
                SigningKey = key,
                AdminAllowedEmails = ["admin@closetmind.test"]
            };
            app.Reply = async (req, ct) =>
            {
                if (req.RequestUri!.Host.Contains("groq", StringComparison.OrdinalIgnoreCase))
                    return new HttpResponseMessage(HttpStatusCode.TooManyRequests)
                    {
                        Content = new StringContent("GROQ_RAW_SECRET_BODY")
                    };
                return await Samples.DefaultPipelineReply(req, ct);
            };

            using var userClient = app.CreateClient();
            userClient.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue(
                "Bearer", MintJwt(key, uid: "user-1", email: "user@example.com", emailVerified: true));
            var suggestReq = JsonSerializer.SerializeToNode(Samples.Outfit())!;
            suggestReq["preferences"] = "gọn gàng";
            using var suggestResp = await userClient.PostAsJsonAsync("/api/outfit-suggestions", suggestReq);
            Expect(suggestResp.StatusCode == HttpStatusCode.OK, $"Expected fallback 200, got {suggestResp.StatusCode}");

            using var adminClient = app.CreateClient();
            adminClient.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue(
                "Bearer", MintJwt(key, uid: "admin-1", email: "admin@closetmind.test", emailVerified: true));
            using var overviewResp = await adminClient.GetAsync("/api/admin/overview");
            Expect(overviewResp.StatusCode == HttpStatusCode.OK, $"Expected 200, got {overviewResp.StatusCode}");

            var rawJson = await overviewResp.Content.ReadAsStringAsync();
            Expect(!rawJson.Contains("GROQ_RAW_SECRET_BODY", StringComparison.Ordinal), "Raw provider error leaked into admin overview");

            var body = JsonDocument.Parse(rawJson).RootElement;
            Expect(body.GetProperty("scope").GetString() == "instance", "Expected instance scope");
            var llmCap = body.GetProperty("capabilities").GetProperty("llm");
            Expect(llmCap.GetProperty("totalRequests").GetInt64() == 2, "Expected 2 llm requests");
            Expect(llmCap.GetProperty("successCount").GetInt64() == 2, "Expected 2 llm successes");
            Expect(llmCap.GetProperty("fallbackCount").GetInt64() == 2, "Expected 2 llm fallbacks");

            var providers = body.GetProperty("providers").EnumerateArray().ToList();
            var groq = providers.Single(p => p.GetProperty("group").GetString() == "llm" && p.GetProperty("name").GetString() == "groq");
            Expect(groq.GetProperty("status").GetString() == "degraded", $"Expected groq degraded, got {groq.GetProperty("status")}");
            Expect(groq.GetProperty("lastFailureCode").GetInt32() == 429, "Expected groq lastFailureCode 429");

            var gemini = providers.Single(p => p.GetProperty("group").GetString() == "llm" && p.GetProperty("name").GetString() == "gemini");
            Expect(gemini.GetProperty("status").GetString() == "healthy", $"Expected gemini healthy, got {gemini.GetProperty("status")}");

            var hourBucket = body.GetProperty("hourlyUtc")[14];
            Expect(hourBucket.GetProperty("llmRequests").GetInt32() == 2, "Expected 2 llm requests in hour 14");
            Expect(hourBucket.GetProperty("fallbacks").GetInt32() == 2, "Expected 2 fallbacks in hour 14");
        }));

        tests.Add(("admin overview tracks try-on cache hit rate, zero-PII quota, and does not consume standard quota", async () =>
        {
            using var rsa = RSA.Create(2048);
            var key = new RsaSecurityKey(rsa) { KeyId = "k1" };
            using var app = new ApiFactory
            {
                RequireAuth = true,
                SigningKey = key,
                AdminAllowedEmails = ["admin@closetmind.test"]
            };
            app.Reply = Samples.FashnReply;

            using var userClient = app.CreateClient();
            userClient.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue(
                "Bearer", MintJwt(key, uid: "secret-uid-123", email: "user@example.com", emailVerified: true));

            using var form1 = Samples.TryOn();
            using var tryOn1 = await userClient.PostAsync("/api/try-on", form1);
            Expect(tryOn1.StatusCode == HttpStatusCode.OK, $"First try-on failed: {tryOn1.StatusCode}");

            using var form2 = Samples.TryOn();
            using var tryOn2 = await userClient.PostAsync("/api/try-on", form2);
            Expect(tryOn2.StatusCode == HttpStatusCode.OK, $"Second try-on failed: {tryOn2.StatusCode}");

            app.Reply = Samples.DefaultPipelineReply;
            using var suggest = await userClient.PostAsJsonAsync("/api/outfit-suggestions", Samples.Outfit());
            Expect(suggest.StatusCode == HttpStatusCode.OK, $"Suggest failed: {suggest.StatusCode}");

            using var adminClient = app.CreateClient();
            adminClient.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue(
                "Bearer", MintJwt(key, uid: "admin-uid", email: "admin@closetmind.test", emailVerified: true));

            using var firstAdmin = await adminClient.GetAsync("/api/admin/overview");
            using var secondAdmin = await adminClient.GetAsync("/api/admin/overview");
            Expect(firstAdmin.StatusCode == HttpStatusCode.OK && secondAdmin.StatusCode == HttpStatusCode.OK, "Admin overview failed");

            var rawJson = await secondAdmin.Content.ReadAsStringAsync();
            Expect(!rawJson.Contains("secret-uid-123", StringComparison.Ordinal), "User UID leaked in admin overview");
            Expect(!rawJson.Contains("admin@closetmind.test", StringComparison.OrdinalIgnoreCase), "Admin email leaked in admin overview");

            var body = JsonDocument.Parse(rawJson).RootElement;
            var tryOnCap = body.GetProperty("capabilities").GetProperty("tryOn");
            Expect(tryOnCap.GetProperty("cacheMissCount").GetInt64() == 1, "Expected 1 try-on cache miss");
            Expect(tryOnCap.GetProperty("cacheHitCount").GetInt64() == 1, "Expected 1 try-on cache hit");
            Expect(Math.Abs(tryOnCap.GetProperty("cacheHitRate").GetDouble() - 0.5) < 0.001, "Expected 0.5 try-on cache hit rate");

            var quota = body.GetProperty("dailyQuota");
            Expect(quota.GetProperty("tryOnGlobalUsed").GetInt32() == 1, "Expected 1 global try-on unit consumed");
            Expect(quota.GetProperty("standardTotalRequests").GetInt32() == 1, "Admin overview must not consume standard AI quota");
        }));

        tests.Add(("admin overview tracks recognition fallback and weather cache hit/miss", async () =>
        {
            using var rsa = RSA.Create(2048);
            var key = new RsaSecurityKey(rsa) { KeyId = "k1" };
            using var app = new ApiFactory
            {
                RequireAuth = true,
                SigningKey = key,
                AdminAllowedEmails = ["admin@closetmind.test"]
            };
            app.Reply = async (req, ct) =>
            {
                var host = req.RequestUri!.Host;
                if (host.Contains("generativelanguage", StringComparison.OrdinalIgnoreCase))
                    return new HttpResponseMessage(HttpStatusCode.TooManyRequests) { Content = new StringContent("GEMINI_QUOTA") };
                if (host.Contains("open-meteo", StringComparison.OrdinalIgnoreCase))
                    return OpenMeteoResponse();
                if (host.Contains("groq", StringComparison.OrdinalIgnoreCase))
                {
                    var body = await req.Content!.ReadAsStringAsync(ct);
                    if (body.Contains("image_url", StringComparison.Ordinal))
                        return Samples.GroqContent(RecognitionChecks.Draft());
                    if (body.Contains("fashion_intent_parse", StringComparison.Ordinal))
                    {
                        return Samples.GroqContent(new
                        {
                            understood = new[] { "Lịch tuần" },
                            days = Enumerable.Range(0, 3).Select(_ => new
                            {
                                hardRules = Array.Empty<object>(),
                                dressCodeColors = Array.Empty<string>(),
                                dressCodeName = (string?)null,
                                softPreferences = Array.Empty<object>(),
                                styleQueryEn = "clean everyday outfit",
                                genderPreference = "any"
                            }).ToArray()
                        });
                    }
                    return Samples.GroqContent(new
                    {
                        items = Enumerable.Range(0, 3).Select(_ => new
                        {
                            explanation = "Áo trắng phối quần đen và giày trắng gọn gàng.",
                            styleBadges = new[] { "Tông trung tính" }
                        }).ToArray()
                    });
                }
                return await Samples.DefaultPipelineReply(req, ct);
            };

            using var userClient = app.CreateClient();
            userClient.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue(
                "Bearer", MintJwt(key, uid: "user-1", email: "user@example.com", emailVerified: true));

            using var recForm = RecognitionChecks.Image();
            using var recResp = await userClient.PostAsync("/api/garment-recognition", recForm);
            Expect(recResp.StatusCode == HttpStatusCode.OK, $"Recognition failed: {recResp.StatusCode}");

            var weeklyReq = WeeklyRequest();
            using var weekly1 = await userClient.PostAsJsonAsync("/api/weekly-outfits", weeklyReq);
            using var weekly2 = await userClient.PostAsJsonAsync("/api/weekly-outfits", weeklyReq);
            Expect(weekly1.StatusCode == HttpStatusCode.OK && weekly2.StatusCode == HttpStatusCode.OK, "Weekly outfits failed");

            using var adminClient = app.CreateClient();
            adminClient.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue(
                "Bearer", MintJwt(key, uid: "admin-1", email: "admin@closetmind.test", emailVerified: true));
            using var overviewResp = await adminClient.GetAsync("/api/admin/overview");
            var body = await overviewResp.Content.ReadFromJsonAsync<JsonElement>();

            var recCap = body.GetProperty("capabilities").GetProperty("recognition");
            Expect(recCap.GetProperty("totalRequests").GetInt64() == 1, "Expected 1 recognition request");
            Expect(recCap.GetProperty("fallbackCount").GetInt64() == 1, "Expected 1 recognition fallback");

            var weatherCap = body.GetProperty("capabilities").GetProperty("weather");
            Expect(weatherCap.GetProperty("totalRequests").GetInt64() == 2, "Expected 2 weather lookups");
            Expect(weatherCap.GetProperty("cacheMissCount").GetInt64() == 1, "Expected 1 weather cache miss");
            Expect(weatherCap.GetProperty("cacheHitCount").GetInt64() == 1, "Expected 1 weather cache hit");
        }));

        tests.Add(("admin overview enforces dedicated admin-read rate limit and records rejections", async () =>
        {
            var clock = new TestTimeProvider(new DateTimeOffset(2026, 12, 5, 9, 0, 0, TimeSpan.Zero));
            using var rsa = RSA.Create(2048);
            var key = new RsaSecurityKey(rsa) { KeyId = "k1" };
            using var app = new ApiFactory
            {
                Time = clock,
                RequireAuth = true,
                SigningKey = key,
                AdminAllowedEmails = ["admin@closetmind.test"],
                AdminRateLimit = 2
            };

            using var admin1 = app.CreateClient();
            admin1.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue(
                "Bearer", MintJwt(key, uid: "admin-rate-1", email: "admin@closetmind.test", emailVerified: true));

            using var r1 = await admin1.GetAsync("/api/admin/overview");
            using var r2 = await admin1.GetAsync("/api/admin/overview");
            using var r3 = await admin1.GetAsync("/api/admin/overview");
            Expect(r1.StatusCode == HttpStatusCode.OK && r2.StatusCode == HttpStatusCode.OK, "Initial admin calls failed");
            Expect(r3.StatusCode == HttpStatusCode.TooManyRequests, $"Expected 429 on 3rd admin call, got {r3.StatusCode}");
            Expect(r3.Content.Headers.ContentType?.MediaType == "application/problem+json", "Expected ProblemDetails on 429");

            using var admin2 = app.CreateClient();
            admin2.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue(
                "Bearer", MintJwt(key, uid: "admin-rate-2", email: "admin@closetmind.test", emailVerified: true));
            using var overview = await admin2.GetAsync("/api/admin/overview");
            Expect(overview.StatusCode == HttpStatusCode.OK, "Second admin should not be rate-limited");
            var body = await overview.Content.ReadFromJsonAsync<JsonElement>();
            Expect(body.GetProperty("rateLimits").GetProperty("rateLimitRejectedToday").GetInt32() == 1, "Expected 1 rate limit rejection");
            Expect(body.GetProperty("hourlyUtc")[9].GetProperty("rateLimited").GetInt32() == 1, "Expected 1 rateLimited in hour 9");
        }));

        tests.Add(("admin overview resets hourly buckets and daily quota on UTC day rollover", async () =>
        {
            var clock = new TestTimeProvider(new DateTimeOffset(2026, 12, 5, 23, 50, 0, TimeSpan.Zero));
            using var rsa = RSA.Create(2048);
            var key = new RsaSecurityKey(rsa) { KeyId = "k1" };
            using var app = new ApiFactory
            {
                Time = clock,
                RequireAuth = true,
                SigningKey = key,
                AdminAllowedEmails = ["admin@closetmind.test"]
            };

            using var userClient = app.CreateClient();
            userClient.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue(
                "Bearer", MintJwt(key, uid: "user-1", email: "user@example.com", emailVerified: true));
            using var suggest = await userClient.PostAsJsonAsync("/api/outfit-suggestions", Samples.Outfit());
            Expect(suggest.StatusCode == HttpStatusCode.OK, "Suggest failed before midnight");

            clock.Advance(TimeSpan.FromMinutes(20));

            using var adminClient = app.CreateClient();
            adminClient.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue(
                "Bearer", MintJwt(key, uid: "admin-1", email: "admin@closetmind.test", emailVerified: true));
            using var overview = await adminClient.GetAsync("/api/admin/overview");
            Expect(overview.StatusCode == HttpStatusCode.OK, "Admin overview failed after rollover");
            var body = await overview.Content.ReadFromJsonAsync<JsonElement>();

            Expect(body.GetProperty("dailyQuota").GetProperty("utcDate").GetString() == "2026-12-06", "Expected rolled over UTC date");
            Expect(body.GetProperty("dailyQuota").GetProperty("standardTotalRequests").GetInt32() == 0, "Expected daily quota reset after rollover");
            Expect(body.GetProperty("hourlyUtc")[23].GetProperty("llmRequests").GetInt32() == 0, "Expected hour 23 bucket reset on new UTC day");
        }));
    }

    private static HttpResponseMessage GeminiContent(object content) => new(HttpStatusCode.OK)
    {
        Content = JsonContent.Create(new
        {
            candidates = new[]
            {
                new { finishReason = "STOP", content = new { parts = new[] { new { text = JsonSerializer.Serialize(content) } } } }
            }
        })
    };

    private static HttpResponseMessage OpenMeteoResponse()
    {
        var today = DateTimeOffset.UtcNow.UtcDateTime.Date;
        var dates = Enumerable.Range(0, 5).Select(i => today.AddDays(i).ToString("yyyy-MM-dd")).ToArray();
        return new HttpResponseMessage(HttpStatusCode.OK)
        {
            Content = JsonContent.Create(new
            {
                daily = new
                {
                    time = dates,
                    weather_code = new[] { 0, 1, 61, 0, 2 },
                    temperature_2m_min = new[] { 23.0, 24.0, 22.0, 24.0, 25.0 },
                    temperature_2m_max = new[] { 31.0, 32.0, 29.0, 32.0, 33.0 },
                    precipitation_probability_max = new[] { 10, 20, 80, 10, 15 }
                }
            })
        };
    }

    private static object WeeklyRequest()
    {
        var today = DateTimeOffset.UtcNow.UtcDateTime.Date;
        return new
        {
            startDate = today.ToString("yyyy-MM-dd"),
            days = new[]
            {
                new { date = today.ToString("yyyy-MM-dd"), occasion = "study" },
                new { date = today.AddDays(1).ToString("yyyy-MM-dd"), occasion = "casual" },
                new { date = today.AddDays(2).ToString("yyyy-MM-dd"), occasion = "work" }
            },
            location = new { latitude = 10.82, longitude = 106.63 },
            items = new[]
            {
                new { itemId = "a1", name = "Áo trắng", category = "top", colors = new[] { "white" } },
                new { itemId = "a2", name = "Áo xanh", category = "top", colors = new[] { "blue" } },
                new { itemId = "q1", name = "Quần đen", category = "pants", colors = new[] { "black" } },
                new { itemId = "d1", name = "Váy be", category = "dress", colors = new[] { "beige" } },
                new { itemId = "g1", name = "Giày trắng", category = "shoes", colors = new[] { "white" } }
            }
        };
    }

    private static string MintJwt(
        SecurityKey key,
        string? uid,
        string? email,
        bool? emailVerified,
        string projectId = "closetmind-test")
    {
        var now = DateTimeOffset.UtcNow;
        var claims = new Dictionary<string, object>();
        if (uid is not null)
        {
            claims["sub"] = uid;
            claims["user_id"] = uid;
        }
        if (email is not null)
            claims["email"] = email;
        if (emailVerified is not null)
            claims["email_verified"] = emailVerified.Value;

        return new JsonWebTokenHandler().CreateToken(new SecurityTokenDescriptor
        {
            Issuer = $"https://securetoken.google.com/{projectId}",
            Audience = projectId,
            Claims = claims,
            NotBefore = now.AddMinutes(-10).UtcDateTime,
            Expires = now.AddMinutes(30).UtcDateTime,
            SigningCredentials = new SigningCredentials(key, SecurityAlgorithms.RsaSha256)
        });
    }

    private static void Expect(bool condition, string message)
    {
        if (!condition) throw new Exception(message);
    }
}
