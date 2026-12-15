using System.Net;
using System.Net.Http.Json;
using System.Text.Json;
using System.Text.Json.Nodes;

internal static class FashionAiIntegrationChecks
{
    public static void Add(List<(string Name, Func<Task> Run)> tests)
    {
        tests.Add(("fashion-ai recognition: returns enLabel + 22-taxonomy lifeTags and rejects invalid tag", async () =>
        {
            using var okApp = new ApiFactory { RecognitionProviderOrder = ["groq"] };
            okApp.Reply = (_, _) => Task.FromResult(Samples.GroqContent(new
            {
                imageStatus = "single",
                name = "Áo sơ mi trắng",
                category = "top",
                subcategory = "Áo sơ mi",
                colors = new[] { "white" },
                pattern = "solid",
                fit = "relaxed",
                details = new[] { "cổ đức" },
                styleTags = new[] { "tối giản" },
                formality = "smart_casual",
                weatherWeight = "light",
                enLabel = "women white relaxed button-up shirt smart casual",
                lifeTags = new[] { "womenswear", "breathable_hot", "easy_layering" }
            }));
            using var okClient = okApp.CreateClient();
            using var okForm = new MultipartFormDataContent();
            okForm.Add(new ByteArrayContent(Samples.Png), "image", "shirt.png");
            using var okResp = await okClient.PostAsync("/api/garment-recognition", okForm);
            Expect(okResp.StatusCode == HttpStatusCode.OK, $"Expected 200, got {okResp.StatusCode}");
            var okJson = await okResp.Content.ReadFromJsonAsync<JsonElement>();
            Expect(okJson.GetProperty("enLabel").GetString() == "women white relaxed button-up shirt smart casual", "Missing enLabel");
            Expect(okJson.GetProperty("lifeTags").EnumerateArray().Select(x => x.GetString()).SequenceEqual(["womenswear", "breathable_hot", "easy_layering"]), "Unexpected lifeTags");

            using var badApp = new ApiFactory { RecognitionProviderOrder = ["groq"] };
            badApp.Reply = (_, _) => Task.FromResult(Samples.GroqContent(new
            {
                imageStatus = "single",
                name = "Áo sơ mi trắng",
                category = "top",
                subcategory = "Áo sơ mi",
                colors = new[] { "white" },
                pattern = "solid",
                fit = "relaxed",
                details = Array.Empty<string>(),
                styleTags = Array.Empty<string>(),
                formality = "casual",
                weatherWeight = "light",
                enLabel = "white shirt",
                lifeTags = new[] { "not_in_22_taxonomy" }
            }));
            using var badClient = badApp.CreateClient();
            using var badForm = new MultipartFormDataContent();
            badForm.Add(new ByteArrayContent(Samples.Png), "image", "shirt.png");
            using var badResp = await badClient.PostAsync("/api/garment-recognition", badForm);
            Expect(badResp.StatusCode == HttpStatusCode.BadGateway, $"Expected 502 for invalid lifeTag, got {badResp.StatusCode}");
        }));

        tests.Add(("fashion-ai embed: skips accessory, blocks SSRF URL, refreshes metadata on edit, and retries Python 503 once", async () =>
        {
            using var app = new ApiFactory { CloudinaryCloudName = "demo-cloud" };
            var llmCalls = 0;
            var pythonCalls = 0;
            string? receivedServiceKey = null;

            app.Reply = async (req, ct) =>
            {
                if (req.RequestUri!.AbsolutePath == "/ai/embed-garment")
                {
                    pythonCalls++;
                    receivedServiceKey = req.Headers.TryGetValues("X-AI-Service-Key", out var vals) ? vals.FirstOrDefault() : null;
                    if (pythonCalls == 1)
                        return new HttpResponseMessage(HttpStatusCode.ServiceUnavailable) { Content = new StringContent("warming up") };
                    return Samples.FashionAiEmbedJson("g-top-1");
                }
                llmCalls++;
                return await Samples.DefaultPipelineReply(req, ct);
            };

            using var client = app.CreateClient();

            // 1. Accessory is skipped with 0 LLM + 0 Python calls
            using var skipResp = await client.PostAsJsonAsync("/api/garments/embed", new
            {
                itemId = "acc-1",
                name = "Túi tote",
                category = "accessory",
                colors = new[] { "beige" }
            });
            Expect(skipResp.StatusCode == HttpStatusCode.OK, $"Expected 200 skip, got {skipResp.StatusCode}");
            var skipBody = await skipResp.Content.ReadFromJsonAsync<JsonElement>();
            Expect(skipBody.GetProperty("skipped").GetBoolean(), "Expected skipped=true for accessory");
            Expect(llmCalls == 0 && pythonCalls == 0, "Accessory triggered AI calls");

            // 2. Non-Cloudinary URL blocked (400)
            using var ssrfResp = await client.PostAsJsonAsync("/api/garments/embed", new
            {
                itemId = "g-ssrf",
                name = "Áo",
                category = "top",
                colors = new[] { "white" },
                imageUrl = "https://evil.example.com/hack.png",
                enLabel = "white shirt"
            });
            Expect(ssrfResp.StatusCode == HttpStatusCode.BadRequest, $"Expected 400 SSRF block, got {ssrfResp.StatusCode}");

            // 3. Wrong Cloudinary cloudName blocked (400)
            using var wrongCloudResp = await client.PostAsJsonAsync("/api/garments/embed", new
            {
                itemId = "g-cloud",
                name = "Áo",
                category = "top",
                colors = new[] { "white" },
                imageUrl = "https://res.cloudinary.com/other-cloud/image/upload/v1/shirt.png",
                enLabel = "white shirt"
            });
            Expect(wrongCloudResp.StatusCode == HttpStatusCode.BadRequest, $"Expected 400 wrong cloudName, got {wrongCloudResp.StatusCode}");

            // 4. RefreshMetadata=true calls LLM once + Python retries 503 once -> 200
            using var okResp = await client.PostAsJsonAsync("/api/garments/embed", new
            {
                itemId = "g-top-1",
                name = "Áo thun trắng",
                category = "top",
                colors = new[] { "white" },
                imageUrl = "https://res.cloudinary.com/demo-cloud/image/upload/v1/shirt.png",
                refreshMetadata = true
            });
            Expect(okResp.StatusCode == HttpStatusCode.OK, $"Expected 200 after retry, got {okResp.StatusCode}: {await okResp.Content.ReadAsStringAsync()}");
            var okBody = await okResp.Content.ReadFromJsonAsync<JsonElement>();
            Expect(!okBody.GetProperty("skipped").GetBoolean(), "Expected skipped=false");
            Expect(okBody.GetProperty("embeddingInt8Base64").GetString()!.Length > 10, "Missing embeddingInt8Base64");
            Expect(llmCalls == 1 && pythonCalls == 2 && receivedServiceKey == "fake-fashion-ai-key",
                $"Expected 1 LLM call, 2 Python calls (1 retry), and service key header; got llm={llmCalls}, py={pythonCalls}");
        }));

        tests.Add(("fashion-ai quick-suggest: 1-step without ConfirmationToken, zero wardrobe sent to intent LLM, returns understood + missingItems", async () =>
        {
            using var app = new ApiFactory();
            var intentSawWardrobe = false;
            app.Reply = async (req, ct) =>
            {
                if (req.RequestUri!.AbsolutePath == "/ai/recommend")
                {
                    return Samples.FashionAiRecommendJson(
                        mode: "single_top3",
                        singleOutfits: [["d1"]],
                        missingItemsCIR:
                        [
                            new { targetCategory = "outerwear", reason = "Thiếu áo khoác ấm cho trời lạnh.", suggestedQueryEn = "warm wool coat" }
                        ]);
                }
                if (req.RequestUri.Host == "api.groq.com")
                {
                    var payload = await req.Content!.ReadFromJsonAsync<JsonElement>(ct);
                    var schemaName = payload.GetProperty("response_format").GetProperty("json_schema").GetProperty("name").GetString();
                    var userMsg = payload.GetProperty("messages")[1].GetProperty("content").GetString()!;
                    if (schemaName == "fashion_intent_parse")
                    {
                        if (userMsg.Contains("Váy đen bí mật", StringComparison.Ordinal) || userMsg.Contains("\"d1\"", StringComparison.Ordinal))
                            intentSawWardrobe = true;
                        return Samples.GroqContent(new
                        {
                            understood = new[] { "Hẹn hò", "Váy đen" },
                            days = new[]
                            {
                                new
                                {
                                    hardRules = Array.Empty<object>(),
                                    dressCodeColors = new[] { "black" },
                                    dressCodeName = (string?)null,
                                    softPreferences = Array.Empty<object>(),
                                    styleQueryEn = "minimalist black dress date outfit",
                                    genderPreference = "women"
                                }
                            }
                        });
                    }
                    return Samples.GroqContent(new
                    {
                        items = new[]
                        {
                            new { explanation = "Váy đen bí mật phù hợp cho buổi hẹn hò tối giản.", styleBadges = new[] { "Tối giản" } }
                        }
                    });
                }
                return await Samples.DefaultPipelineReply(req, ct);
            };

            using var client = app.CreateClient();
            using var resp = await client.PostAsJsonAsync("/api/outfit-suggestions", new
            {
                occasion = "date",
                preferences = "mặc váy đen tối giản, không đồ đỏ",
                items = new[]
                {
                    new
                    {
                        itemId = "d1",
                        name = "Váy đen bí mật",
                        category = "dress",
                        colors = new[] { "black" },
                        lifeTags = new[] { "womenswear", "midi_maxi" }
                    }
                },
                excludedOutfits = Array.Empty<string[]>()
            });
            Expect(resp.StatusCode == HttpStatusCode.OK, $"Expected 200, got {resp.StatusCode}: {await resp.Content.ReadAsStringAsync()}");
            var body = await resp.Content.ReadFromJsonAsync<JsonElement>();
            Expect(!intentSawWardrobe, "Intent LLM received wardrobe items!");
            Expect(body.GetProperty("understood").GetArrayLength() >= 1, "Missing understood chips");
            Expect(body.GetProperty("outfits")[0].GetProperty("itemIds")[0].GetString() == "d1", "Expected shoeless dress outfit");
            Expect(body.GetProperty("missingItems")[0].GetProperty("targetCategory").GetString() == "outerwear", "Missing CIR alert");
        }));

        tests.Add(("fashion-ai quick-suggest: exhausted skips explanation LLM and LLM 429 propagates cleanly", async () =>
        {
            using var app = new ApiFactory();
            var explanationCalled = false;
            app.Reply = async (req, ct) =>
            {
                if (req.RequestUri!.AbsolutePath == "/ai/recommend")
                    return Samples.FashionAiRecommendJson(mode: "single_top3", status: "exhausted", singleOutfits: [], notice: "Đã hết bộ mới.");
                if (req.RequestUri.Host == "api.groq.com")
                {
                    var payload = await req.Content!.ReadFromJsonAsync<JsonElement>(ct);
                    var schemaName = payload.GetProperty("response_format").GetProperty("json_schema").GetProperty("name").GetString();
                    if (schemaName == "fashion_outfit_explanations")
                        explanationCalled = true;
                    return Samples.GroqContent(new
                    {
                        understood = new[] { "Đi học" },
                        days = new[]
                        {
                            new
                            {
                                hardRules = Array.Empty<object>(),
                                dressCodeColors = Array.Empty<string>(),
                                dressCodeName = (string?)null,
                                softPreferences = Array.Empty<object>(),
                                styleQueryEn = "clean everyday outfit",
                                genderPreference = "any"
                            }
                        }
                    });
                }
                return await Samples.DefaultPipelineReply(req, ct);
            };

            using var client = app.CreateClient();
            using var exResp = await client.PostAsJsonAsync("/api/outfit-suggestions", Samples.Outfit());
            Expect(exResp.StatusCode == HttpStatusCode.OK, $"Expected 200 exhausted, got {exResp.StatusCode}");
            var exBody = await exResp.Content.ReadFromJsonAsync<JsonElement>();
            Expect(exBody.GetProperty("status").GetString() == "exhausted", "Expected exhausted status");
            Expect(!explanationCalled, "Exhausted result called explanation LLM unnecessarily");

            using var rateApp = new ApiFactory { GeminiKey = "" };
            rateApp.Reply = (_, _) => Task.FromResult(new HttpResponseMessage(HttpStatusCode.TooManyRequests) { Content = new StringContent("rate limit") });
            using var rateClient = rateApp.CreateClient();
            using var rateResp = await rateClient.PostAsJsonAsync("/api/outfit-suggestions", Samples.Outfit());
            Expect(rateResp.StatusCode == HttpStatusCode.TooManyRequests, $"Expected 429 propagation, got {rateResp.StatusCode}");
        }));

        tests.Add(("fashion-ai admin: overview tracks fashion-core provider status and telemetry", async () =>
        {
            using var rsa = System.Security.Cryptography.RSA.Create(2048);
            var key = new Microsoft.IdentityModel.Tokens.RsaSecurityKey(rsa) { KeyId = "k1" };
            using var app = new ApiFactory { RequireAuth = true, SigningKey = key, AdminAllowedUids = ["admin-1"] };
            using var client = app.CreateClient();
            var jwt = new Microsoft.IdentityModel.JsonWebTokens.JsonWebTokenHandler().CreateToken(
                new Microsoft.IdentityModel.Tokens.SecurityTokenDescriptor
                {
                    Issuer = "https://securetoken.google.com/closetmind-test",
                    Audience = "closetmind-test",
                    Expires = DateTime.UtcNow.AddMinutes(10),
                    Claims = new Dictionary<string, object> { ["user_id"] = "admin-1" },
                    SigningCredentials = new Microsoft.IdentityModel.Tokens.SigningCredentials(key, Microsoft.IdentityModel.Tokens.SecurityAlgorithms.RsaSha256)
                });
            client.DefaultRequestHeaders.Authorization = new System.Net.Http.Headers.AuthenticationHeaderValue("Bearer", jwt);

            using var suggestResp = await client.PostAsJsonAsync("/api/outfit-suggestions", Samples.Outfit());
            Expect(suggestResp.StatusCode == HttpStatusCode.OK, $"Expected 200 suggest, got {suggestResp.StatusCode}");

            using var overviewResp = await client.GetAsync("/api/admin/overview");
            Expect(overviewResp.StatusCode == HttpStatusCode.OK, $"Expected 200 admin overview, got {overviewResp.StatusCode}");
            var overview = await overviewResp.Content.ReadFromJsonAsync<JsonElement>();
            var fashionProvider = overview.GetProperty("providers").EnumerateArray()
                .FirstOrDefault(p => p.GetProperty("group").GetString() == "fashionAi" && p.GetProperty("name").GetString() == "fashion-core");
            Expect(fashionProvider.ValueKind == JsonValueKind.Object, "Missing fashionAi:fashion-core in admin overview");
            Expect(fashionProvider.GetProperty("successCount").GetInt64() >= 1, "Expected fashion-core successCount >= 1");
        }));
    }

    private static void Expect(bool condition, string message)
    {
        if (!condition) throw new Exception(message);
    }
}
