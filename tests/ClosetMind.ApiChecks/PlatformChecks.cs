using System.Net;
using System.Net.Http.Headers;
using System.Net.Http.Json;
using System.Security.Cryptography;
using System.Text.Json;
using System.Text.Json.Nodes;
using Microsoft.IdentityModel.JsonWebTokens;
using Microsoft.IdentityModel.Tokens;

internal static class PlatformChecks
{
    internal static void Add(List<(string Name, Func<Task> Run)> tests)
    {
        tests.Add(("health returns 200 ok anonymously even when auth and tight rate limits are enabled", async () =>
        {
            using var rsa = RSA.Create(2048);
            using var app = new ApiFactory
            {
                RequireAuth = true,
                SigningKey = new RsaSecurityKey(rsa) { KeyId = "k1" },
                StandardRateLimit = 1,
                TryOnRateLimit = 1
            };
            using var client = app.CreateClient();
            for (var i = 0; i < 4; i++)
            {
                using var response = await client.GetAsync("/health");
                Expect(response.StatusCode == HttpStatusCode.OK, $"Expected 200 on /health, got {response.StatusCode}");
                var body = await response.Content.ReadFromJsonAsync<JsonElement>();
                Expect(body.GetProperty("status").GetString() == "ok", "Unexpected /health payload");
            }
        }));

        tests.Add(("confirmation token survives across independent stateless instances with the same secret", async () =>
        {
            const string sharedSecret = "shared-cloud-run-hmac-secret-at-least-32-bytes!";
            using var instanceA = new ApiFactory { ConfirmationTokenSecret = sharedSecret };
            using var instanceB = new ApiFactory { ConfirmationTokenSecret = sharedSecret };
            using var instanceC = new ApiFactory { ConfirmationTokenSecret = "different-cloud-run-hmac-secret-at-least-32-bytes!" };

            var request = PreferenceRequest();
            instanceA.Reply = (_, _) => Task.FromResult(Samples.GroqContent(new
            {
                rules = new[] { new { mode = "exclude", category = "top", field = "colors", value = "brown" } },
                softPreferences = "",
                unresolved = Array.Empty<string>()
            }));
            using var clientA = instanceA.CreateClient();
            using var analyze = await clientA.PostAsJsonAsync("/api/outfit-suggestions/preferences", request);
            Expect(analyze.StatusCode == HttpStatusCode.OK, $"Analyze failed: {analyze.StatusCode}");
            var token = (await analyze.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("confirmationToken").GetString();
            Expect(!string.IsNullOrWhiteSpace(token) && token.StartsWith("v1."), "Expected versioned HMAC token");
            request["confirmationToken"] = token;

            instanceB.Reply = (_, _) => Task.FromResult(Samples.GroqResult(["a2", "q1"]));
            using var clientB = instanceB.CreateClient();
            using var accepted = await clientB.PostAsJsonAsync("/api/outfit-suggestions", request);
            Expect(accepted.StatusCode == HttpStatusCode.OK, $"Same-secret instance rejected token: {accepted.StatusCode}");

            instanceC.Reply = (_, _) => throw new Exception("Wrong-secret token reached provider");
            using var clientC = instanceC.CreateClient();
            using var rejected = await clientC.PostAsJsonAsync("/api/outfit-suggestions", request);
            Expect(rejected.StatusCode == HttpStatusCode.Conflict, $"Different-secret instance accepted token: {rejected.StatusCode}");
        }));

        tests.Add(("confirmation token expires after configured TTL without calling provider", async () =>
        {
            var clock = new TestTimeProvider(new DateTimeOffset(2026, 11, 23, 10, 0, 0, TimeSpan.Zero));
            using var app = new ApiFactory { Time = clock, ConfirmationTokenTtlMinutes = 30 };
            var request = PreferenceRequest();
            app.Reply = (_, _) => Task.FromResult(Samples.GroqContent(new
            {
                rules = new[] { new { mode = "exclude", category = "top", field = "colors", value = "brown" } },
                softPreferences = "",
                unresolved = Array.Empty<string>()
            }));
            using var client = app.CreateClient();
            using var analyze = await client.PostAsJsonAsync("/api/outfit-suggestions/preferences", request);
            request["confirmationToken"] = (await analyze.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("confirmationToken").GetString();

            clock.Advance(TimeSpan.FromMinutes(31));
            app.Reply = (_, _) => throw new Exception("Expired token reached provider");
            using var response = await client.PostAsJsonAsync("/api/outfit-suggestions", request);
            Expect(response.StatusCode == HttpStatusCode.Conflict, $"Expired token was accepted: {response.StatusCode}");
        }));

        tests.Add(("confirmation token is bound to authenticated uid and cannot be replayed by another user", async () =>
        {
            using var rsa = RSA.Create(2048);
            var key = new RsaSecurityKey(rsa) { KeyId = "k1" };
            using var app = new ApiFactory { RequireAuth = true, SigningKey = key };
            var request = PreferenceRequest();
            app.Reply = (_, _) => Task.FromResult(Samples.GroqContent(new
            {
                rules = new[] { new { mode = "exclude", category = "top", field = "colors", value = "brown" } },
                softPreferences = "",
                unresolved = Array.Empty<string>()
            }));

            using var clientA = app.CreateClient();
            clientA.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue("Bearer", MintJwt(key, uid: "user-a"));
            using var analyze = await clientA.PostAsJsonAsync("/api/outfit-suggestions/preferences", request);
            Expect(analyze.StatusCode == HttpStatusCode.OK, $"Analyze for user-a failed: {analyze.StatusCode}");
            request["confirmationToken"] = (await analyze.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("confirmationToken").GetString();

            using var clientB = app.CreateClient();
            clientB.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue("Bearer", MintJwt(key, uid: "user-b"));
            app.Reply = (_, _) => throw new Exception("Cross-user token reached provider");
            using var replayed = await clientB.PostAsJsonAsync("/api/outfit-suggestions", request);
            Expect(replayed.StatusCode == HttpStatusCode.Conflict, $"Cross-user token was accepted: {replayed.StatusCode}");

            app.Reply = (_, _) => Task.FromResult(Samples.GroqResult(["a2", "q1"]));
            using var owner = await clientA.PostAsJsonAsync("/api/outfit-suggestions", request);
            Expect(owner.StatusCode == HttpStatusCode.OK, $"Owner token failed: {owner.StatusCode}");
        }));

        tests.Add(("confirmation token reports 503 when signing secret is missing", async () =>
        {
            using var app = new ApiFactory { ConfirmationTokenSecret = "" };
            using var client = app.CreateClient();
            var request = JsonSerializer.SerializeToNode(Samples.Outfit())!;
            request["preferences"] = "";
            using var response = await client.PostAsJsonAsync("/api/outfit-suggestions/preferences", request);
            Expect(response.StatusCode == HttpStatusCode.ServiceUnavailable, $"Expected 503 for missing secret, got {response.StatusCode}");
        }));

        foreach (var endpoint in new[] { "/api/outfit-suggestions", "/api/outfit-suggestions/preferences", "/api/garment-recognition", "/api/try-on" })
        {
            tests.Add(($"auth rejects missing bearer token on {endpoint} without calling provider", async () =>
            {
                using var rsa = RSA.Create(2048);
                using var app = new ApiFactory
                {
                    RequireAuth = true,
                    SigningKey = new RsaSecurityKey(rsa) { KeyId = "k1" }
                };
                app.Reply = (_, _) => throw new Exception("Unauthenticated request reached provider");
                using var client = app.CreateClient();
                using var content = ContentFor(endpoint);
                using var response = await client.PostAsync(endpoint, content);
                Expect(response.StatusCode == HttpStatusCode.Unauthorized, $"Expected 401 on {endpoint}, got {response.StatusCode}");
            }));
        }

        foreach (var kind in new[] { "malformed", "wrong-key", "expired", "wrong-audience", "wrong-issuer", "missing-sub" })
        {
            tests.Add(($"auth rejects invalid firebase jwt: {kind}", async () =>
            {
                using var rsa = RSA.Create(2048);
                using var otherRsa = RSA.Create(2048);
                var key = new RsaSecurityKey(rsa) { KeyId = "k1" };
                var otherKey = new RsaSecurityKey(otherRsa) { KeyId = "k2" };
                using var app = new ApiFactory { RequireAuth = true, SigningKey = key };
                app.Reply = (_, _) => throw new Exception("Invalid token reached provider");
                using var client = app.CreateClient();
                var token = kind switch
                {
                    "malformed" => "not-a-jwt",
                    "wrong-key" => MintJwt(otherKey, uid: "user-1"),
                    "expired" => MintJwt(key, uid: "user-1", expires: DateTimeOffset.UtcNow.AddMinutes(-5)),
                    "wrong-audience" => MintJwt(key, uid: "user-1", audience: "other-project"),
                    "wrong-issuer" => MintJwt(key, uid: "user-1", issuer: "https://securetoken.google.com/other-project"),
                    _ => MintJwt(key, uid: null)
                };
                client.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue("Bearer", token);
                using var response = await client.PostAsJsonAsync("/api/outfit-suggestions", Samples.Outfit());
                Expect(response.StatusCode == HttpStatusCode.Unauthorized, $"Expected 401 for {kind}, got {response.StatusCode}");
            }));
        }

        tests.Add(("auth accepts valid firebase jwt and per-user rate limit isolates users", async () =>
        {
            using var rsa = RSA.Create(2048);
            var key = new RsaSecurityKey(rsa) { KeyId = "k1" };
            using var app = new ApiFactory
            {
                RequireAuth = true,
                SigningKey = key,
                StandardRateLimit = 2
            };
            var calls = 0;
            app.Reply = (_, _) => { calls++; return Task.FromResult(Samples.GroqResult(["a1", "q1", "g1"])); };

            using var userA = app.CreateClient();
            userA.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue("Bearer", MintJwt(key, uid: "user-a"));
            using var userB = app.CreateClient();
            userB.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue("Bearer", MintJwt(key, uid: "user-b"));

            using var a1 = await userA.PostAsJsonAsync("/api/outfit-suggestions", Samples.Outfit());
            using var a2 = await userA.PostAsJsonAsync("/api/outfit-suggestions", Samples.Outfit());
            using var a3 = await userA.PostAsJsonAsync("/api/outfit-suggestions", Samples.Outfit());
            Expect(a1.StatusCode == HttpStatusCode.OK && a2.StatusCode == HttpStatusCode.OK, "Initial user-a calls failed");
            Expect(a3.StatusCode == HttpStatusCode.TooManyRequests, $"Expected 429 on 3rd call, got {a3.StatusCode}");
            Expect(a3.Content.Headers.ContentType?.MediaType == "application/problem+json", "Rate limit did not return ProblemDetails");
            Expect(a3.Headers.Contains("Retry-After"), "Rate limit missing Retry-After header");

            using var b1 = await userB.PostAsJsonAsync("/api/outfit-suggestions", Samples.Outfit());
            Expect(b1.StatusCode == HttpStatusCode.OK, $"user-b was blocked by user-a quota: {b1.StatusCode}");
            Expect(calls == 3, $"Rate-limited request still called provider (calls={calls})");
        }));

        tests.Add(("try-on uses its own stricter per-user rate limit without calling provider", async () =>
        {
            using var rsa = RSA.Create(2048);
            var key = new RsaSecurityKey(rsa) { KeyId = "k1" };
            using var app = new ApiFactory
            {
                RequireAuth = true,
                SigningKey = key,
                StandardRateLimit = 10,
                TryOnRateLimit = 1
            };
            var calls = 0;
            app.Reply = (req, ct) => { calls++; return Samples.FashnReply(req, ct); };
            using var client = app.CreateClient();
            client.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue("Bearer", MintJwt(key, uid: "tryon-user"));

            using var firstForm = Samples.TryOn();
            using var first = await client.PostAsync("/api/try-on", firstForm);
            Expect(first.StatusCode == HttpStatusCode.OK, $"First try-on failed: {first.StatusCode}");
            var callsAfterFirst = calls;

            using var secondForm = Samples.TryOn();
            using var second = await client.PostAsync("/api/try-on", secondForm);
            Expect(second.StatusCode == HttpStatusCode.TooManyRequests, $"Expected 429 on second try-on, got {second.StatusCode}");
            Expect(calls == callsAfterFirst, "Rate-limited try-on reached provider");
        }));

        tests.Add(("cors allows only configured origins and blocks others", async () =>
        {
            using var app = new ApiFactory { AllowedOrigins = ["https://app.closetmind.dev"] };
            using var client = app.CreateClient();

            using var allowed = new HttpRequestMessage(HttpMethod.Options, "/health");
            allowed.Headers.Add("Origin", "https://app.closetmind.dev");
            allowed.Headers.Add("Access-Control-Request-Method", "GET");
            using var allowedResp = await client.SendAsync(allowed);
            Expect(allowedResp.Headers.TryGetValues("Access-Control-Allow-Origin", out var values) &&
                values.Contains("https://app.closetmind.dev"), "Allowed origin missing CORS header");

            using var blocked = new HttpRequestMessage(HttpMethod.Options, "/health");
            blocked.Headers.Add("Origin", "https://evil.example.com");
            blocked.Headers.Add("Access-Control-Request-Method", "GET");
            using var blockedResp = await client.SendAsync(blocked);
            Expect(!blockedResp.Headers.Contains("Access-Control-Allow-Origin"), "Disallowed origin received CORS header");
        }));

        tests.Add(("media upload-signature enforces daily quota and security headers are applied globally", async () =>
        {
            using var rsa = RSA.Create(2048);
            var key = new RsaSecurityKey(rsa) { KeyId = "k1" };
            using var app = new ApiFactory
            {
                RequireAuth = true,
                SigningKey = key,
                CloudinaryCloudName = "demo-cloud",
                CloudinaryApiKey = "cloud-key",
                CloudinaryApiSecret = "cloud-secret-xyz",
                StandardDailyPerUser = 2,
                Reply = (_, _) => Task.FromResult(Samples.GroqContent(new
                {
                    rules = new[] { new { mode = "exclude", category = "top", field = "colors", value = "brown" } },
                    softPreferences = "",
                    unresolved = Array.Empty<string>()
                }))
            };
            using var client = app.CreateClient();
            client.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue("Bearer", MintJwt(key, uid: "quota-media-user"));

            using var prefResp = await client.PostAsJsonAsync("/api/outfit-suggestions/preferences", PreferenceRequest());
            Expect(prefResp.StatusCode == HttpStatusCode.OK, $"Preference failed: {prefResp.StatusCode}");
            Expect(prefResp.Headers.CacheControl?.NoStore == true, "Preference endpoint missing Cache-Control: no-store");

            using var first = await client.PostAsJsonAsync("/api/media/upload-signature", new { purpose = "garments" });
            Expect(first.StatusCode == HttpStatusCode.OK, $"First signature failed: {first.StatusCode}");
            Expect(first.Headers.GetValues("X-Content-Type-Options").Single() == "nosniff", "Missing nosniff header");
            Expect(first.Headers.GetValues("X-Frame-Options").Single() == "DENY", "Missing X-Frame-Options header");
            Expect(first.Headers.GetValues("Referrer-Policy").Single() == "no-referrer", "Missing Referrer-Policy header");

            using var second = await client.PostAsJsonAsync("/api/media/upload-signature", new { purpose = "garments" });
            Expect(second.StatusCode == HttpStatusCode.TooManyRequests, $"Expected 429 on second upload-signature, got {second.StatusCode}");
        }));

        tests.Add(("try-on cache is isolated per uid and anonymous firebase tokens are rejected", async () =>
        {
            var calls = 0;
            using var rsa = RSA.Create(2048);
            var key = new RsaSecurityKey(rsa) { KeyId = "k1" };
            using var app = new ApiFactory
            {
                RequireAuth = true,
                SigningKey = key,
                FashnToken = "hf-token",
                ModalEndpointUrl = "https://modal.example.com/tryon",
                ModalSecret = "modal-secret",
                Reply = (_, _) => { calls++; return Task.FromResult(ModalPngReply()); }
            };
            using var clientA = app.CreateClient();
            clientA.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue("Bearer", MintJwt(key, uid: "user-a"));
            using var formA = Samples.TryOn();
            using var respA = await clientA.PostAsync("/api/try-on", formA);
            Expect(respA.StatusCode == HttpStatusCode.OK && respA.Headers.GetValues("X-TryOn-Cache").Single() == "MISS", "User A should miss");

            using var clientB = app.CreateClient();
            clientB.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue("Bearer", MintJwt(key, uid: "user-b"));
            using var formB = Samples.TryOn();
            using var respB = await clientB.PostAsync("/api/try-on", formB);
            Expect(respB.StatusCode == HttpStatusCode.OK && respB.Headers.GetValues("X-TryOn-Cache").Single() == "MISS", "User B must not hit User A cache");
            Expect(calls == 2, $"Expected 2 provider calls for isolated users, got {calls}");

            using var anonClient = app.CreateClient();
            anonClient.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue("Bearer", MintJwt(key, uid: "anon-1", signInProvider: "anonymous"));
            using var anonResp = await anonClient.PostAsJsonAsync("/api/media/upload-signature", new { purpose = "garments" });
            Expect(anonResp.StatusCode == HttpStatusCode.Unauthorized, $"Expected 401 for anonymous firebase provider, got {anonResp.StatusCode}");
        }));

        tests.Add(("try-on concurrency gate returns 429 under burst and staging/production hardenings hold", async () =>
        {
            var firstEntered = new TaskCompletionSource(TaskCreationOptions.RunContinuationsAsynchronously);
            var releaseFirst = new TaskCompletionSource(TaskCreationOptions.RunContinuationsAsynchronously);
            using var app = new ApiFactory
            {
                FashnToken = "hf-token",
                ModalEndpointUrl = "https://modal.example.com/tryon",
                ModalSecret = "modal-secret",
                TryOnMaxConcurrent = 1,
                Reply = async (_, ct) =>
                {
                    firstEntered.TrySetResult();
                    await releaseFirst.Task.WaitAsync(ct);
                    return ModalPngReply();
                }
            };
            using var client1 = app.CreateClient();
            using var form1 = Samples.TryOn();
            var task1 = client1.PostAsync("/api/try-on", form1);
            await firstEntered.Task.WaitAsync(TimeSpan.FromSeconds(5));

            using var client2 = app.CreateClient();
            using var form2 = Samples.TryOn();
            using var resp2 = await client2.PostAsync("/api/try-on", form2);
            Expect(resp2.StatusCode == HttpStatusCode.TooManyRequests, $"Expected 429 when concurrency gate full, got {resp2.StatusCode}");

            releaseFirst.TrySetResult();
            using var resp1 = await task1;
            Expect(resp1.StatusCode == HttpStatusCode.OK, $"First concurrent try-on failed: {resp1.StatusCode}");

            // Staging environment with Auth:Enabled=false must fail startup validation
            var stagingFailed = false;
            try
            {
                using var stagingApp = new ApiFactory { EnvironmentName = "Staging" };
                _ = stagingApp.CreateClient();
            }
            catch
            {
                stagingFailed = true;
            }
            Expect(stagingFailed, "Staging allowed Auth:Enabled=false");

            // Production rejects http:// CORS origin
            var prodCorsFailed = false;
            try
            {
                using var badCorsApp = new ApiFactory
                {
                    EnvironmentName = "Production",
                    RequireAuth = true,
                    FirebaseProjectId = "closetmind-test",
                    AllowedOrigins = ["http://insecure.example.com"]
                };
                _ = badCorsApp.CreateClient();
            }
            catch
            {
                prodCorsFailed = true;
            }
            Expect(prodCorsFailed, "Production allowed http:// CORS origin");

            // Production suppresses X-TryOn-Cache header
            using var rsa = RSA.Create(2048);
            var prodKey = new RsaSecurityKey(rsa) { KeyId = "k1" };
            using var prodApp = new ApiFactory
            {
                EnvironmentName = "Production",
                RequireAuth = true,
                SigningKey = prodKey,
                ModalEndpointUrl = "https://modal.example.com/tryon",
                ModalSecret = "modal-secret",
                Reply = (_, _) => Task.FromResult(ModalPngReply())
            };
            using var prodClient = prodApp.CreateClient();
            prodClient.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue("Bearer", MintJwt(prodKey, uid: "prod-user"));
            using var prodForm = Samples.TryOn();
            using var prodResp = await prodClient.PostAsync("/api/try-on", prodForm);
            Expect(prodResp.StatusCode == HttpStatusCode.OK, $"Production try-on failed: {prodResp.StatusCode}");
            Expect(!prodResp.Headers.Contains("X-TryOn-Cache"), "Production leaked X-TryOn-Cache header");
        }));

        tests.Add(("omnitry user quota 429 is not swallowed into 200 accessories-skipped", async () =>
        {
            using var app = new ApiFactory
            {
                ModalEndpointUrl = "https://modal.example.com/tryon",
                ModalSecret = "modal-secret",
                OmniTryEndpointUrl = "https://modal.example.com/omnitry",
                OmniTrySecret = "omni-secret",
                TryOnDailyPerUser = 1,
                Reply = (_, _) => Task.FromResult(ModalPngReply())
            };
            using var client = app.CreateClient();
            using var form = new MultipartFormDataContent();
            var personBytes = new ByteArrayContent(Samples.Png);
            personBytes.Headers.ContentType = new MediaTypeHeaderValue("image/png");
            form.Add(personBytes, "PersonImage", "person.png");
            var topBytes = new ByteArrayContent(Samples.Png);
            topBytes.Headers.ContentType = new MediaTypeHeaderValue("image/png");
            form.Add(topBytes, "GarmentImages", "top.png");
            var shoesBytes = new ByteArrayContent(Samples.Png);
            shoesBytes.Headers.ContentType = new MediaTypeHeaderValue("image/png");
            form.Add(shoesBytes, "GarmentImages", "shoes.png");
            form.Add(new StringContent("tops"), "Categories");
            form.Add(new StringContent("shoes"), "Categories");
            form.Add(new StringContent("true"), "ConsentConfirmed");

            using var resp = await client.PostAsync("/api/try-on/outfit", form);
            Expect(resp.StatusCode == HttpStatusCode.TooManyRequests, $"Expected 429 when OmniTry hits user quota, got {resp.StatusCode}");
        }));
    }

    private static HttpResponseMessage ModalPngReply() => new(HttpStatusCode.OK)
    {
        Content = new ByteArrayContent(Samples.Png)
        {
            Headers = { ContentType = new MediaTypeHeaderValue("image/png") }
        }
    };

    private static HttpContent ContentFor(string endpoint) => endpoint switch
    {
        "/api/try-on" => Samples.TryOn(),
        "/api/garment-recognition" => RecognitionChecks.Image(),
        _ => JsonContent.Create(Samples.Outfit())
    };

    private static JsonNode PreferenceRequest() => JsonSerializer.SerializeToNode(new
    {
        occasion = "study",
        preferences = "ko dùng áo màu nâu",
        items = new[]
        {
            new { itemId = "a1", name = "Áo nâu", category = "top", colors = new[] { "brown" }, pattern = "solid" },
            new { itemId = "a2", name = "Áo trắng", category = "top", colors = new[] { "white" }, pattern = "solid" },
            new { itemId = "q1", name = "Quần đen", category = "pants", colors = new[] { "black" }, pattern = "solid" }
        }
    })!;

    private static string MintJwt(
        SecurityKey key,
        string? uid,
        string projectId = "closetmind-test",
        string? issuer = null,
        string? audience = null,
        DateTimeOffset? expires = null,
        string? signInProvider = null)
    {
        var now = DateTimeOffset.UtcNow;
        var claims = new Dictionary<string, object>();
        if (uid is not null)
        {
            claims["sub"] = uid;
            claims["user_id"] = uid;
        }
        if (signInProvider is not null)
        {
            claims["firebase"] = new Dictionary<string, object> { ["sign_in_provider"] = signInProvider };
        }
        return new JsonWebTokenHandler().CreateToken(new SecurityTokenDescriptor
        {
            Issuer = issuer ?? $"https://securetoken.google.com/{projectId}",
            Audience = audience ?? projectId,
            Claims = claims,
            NotBefore = now.AddMinutes(-10).UtcDateTime,
            Expires = (expires ?? now.AddMinutes(30)).UtcDateTime,
            SigningCredentials = new SigningCredentials(key, SecurityAlgorithms.RsaSha256)
        });
    }

    private static void Expect(bool condition, string message)
    {
        if (!condition) throw new Exception(message);
    }
}

internal sealed class TestTimeProvider(DateTimeOffset start) : TimeProvider
{
    private DateTimeOffset now = start;
    public override DateTimeOffset GetUtcNow() => now;
    public void Advance(TimeSpan delta) => now = now.Add(delta);
}
