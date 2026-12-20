using System.Net;
using System.Net.Http.Json;
using System.Text.Json;
using System.Text.Json.Nodes;

internal static class M2aChecks
{
    public static void Add(List<(string Name, Func<Task> Run)> tests)
    {
        tests.Add(("m2a playbook sends only the selected stylePreset to intent LLM", async () =>
        {
            using var app = new ApiFactory();
            string? capturedIntentUser = null;
            app.Reply = async (message, ct) =>
            {
                if (message.RequestUri!.Host == "api.groq.com")
                {
                    var raw = await message.Content!.ReadAsStringAsync(ct);
                    if (raw.Contains("fashion_intent_parse", StringComparison.Ordinal))
                    {
                        var payload = JsonDocument.Parse(raw).RootElement;
                        capturedIntentUser = payload.GetProperty("messages")[1].GetProperty("content").GetString();
                    }
                    return await Samples.DefaultPipelineReply(
                        new HttpRequestMessage(HttpMethod.Post, message.RequestUri) { Content = new StringContent(raw, System.Text.Encoding.UTF8, "application/json") },
                        ct);
                }
                return await Samples.DefaultPipelineReply(message, ct);
            };

            var request = JsonSerializer.SerializeToNode(Samples.Outfit())!;
            request["stylePreset"] = "old_money";
            request["preferences"] = "gọn gàng";
            using var client = app.CreateClient();
            using var response = await client.PostAsJsonAsync("/api/outfit-suggestions", request);
            Expect(response.StatusCode == HttpStatusCode.OK, $"Expected 200, got {response.StatusCode}: {await response.Content.ReadAsStringAsync()}");
            Expect(capturedIntentUser is not null, "Missing intent LLM call");
            using var input = JsonDocument.Parse(capturedIntentUser!);
            Expect(input.RootElement.GetProperty("stylePreset").GetString() == "old_money", "Wrong stylePreset sent");
            Expect(input.RootElement.GetProperty("stylePresetLabelVi").GetString() == "Cổ điển tinh tế", "Wrong stylePresetLabelVi");
            Expect(!capturedIntentUser!.Contains("Đường phố năng động", StringComparison.Ordinal), "Unselected preset leaked into prompt");
        }));

        tests.Add(("m2a playbook defaults to auto when stylePreset is omitted and rejects invalid preset", async () =>
        {
            using var app = new ApiFactory();
            string? capturedStylePreset = null;
            var calls = 0;
            app.Reply = async (message, ct) =>
            {
                calls++;
                if (message.RequestUri!.Host == "api.groq.com")
                {
                    var raw = await message.Content!.ReadAsStringAsync(ct);
                    if (raw.Contains("fashion_intent_parse", StringComparison.Ordinal))
                    {
                        var payload = JsonDocument.Parse(raw).RootElement;
                        using var input = JsonDocument.Parse(payload.GetProperty("messages")[1].GetProperty("content").GetString()!);
                        capturedStylePreset = input.RootElement.GetProperty("stylePreset").GetString();
                    }
                    return await Samples.DefaultPipelineReply(
                        new HttpRequestMessage(HttpMethod.Post, message.RequestUri) { Content = new StringContent(raw, System.Text.Encoding.UTF8, "application/json") },
                        ct);
                }
                return await Samples.DefaultPipelineReply(message, ct);
            };

            using var client = app.CreateClient();
            var okReq = JsonSerializer.SerializeToNode(Samples.Outfit())!;
            okReq["preferences"] = "gọn gàng";
            using var okResponse = await client.PostAsJsonAsync("/api/outfit-suggestions", okReq);
            Expect(okResponse.StatusCode == HttpStatusCode.OK && capturedStylePreset == "auto", "Omitted stylePreset did not default to auto");
            var callsAfterOk = calls;

            var invalid = JsonSerializer.SerializeToNode(Samples.Outfit())!;
            invalid["stylePreset"] = "gothic";
            using var badResponse = await client.PostAsJsonAsync("/api/outfit-suggestions", invalid);
            Expect(badResponse.StatusCode == HttpStatusCode.BadRequest && calls == callsAfterOk, "Invalid stylePreset reached provider");
            Expect(badResponse.Content.Headers.ContentType?.MediaType == "application/problem+json", "Expected ProblemDetails");
        }));

        tests.Add(("m2a recognition schema and parser support formality, weatherWeight, enLabel, and lifeTags including null and invalid values", async () =>
        {
            using var app = new ApiFactory();
            app.Reply = async (req, ct) =>
            {
                var body = await req.Content!.ReadFromJsonAsync<JsonElement>(ct);
                var schema = body.GetProperty("generationConfig").GetProperty("responseJsonSchema");
                var required = schema.GetProperty("required").EnumerateArray().Select(x => x.GetString()).ToArray();
                Expect(required.Contains("formality") && required.Contains("weatherWeight") &&
                       required.Contains("enLabel") && required.Contains("lifeTags"),
                    "Recognition schema missing required fields");
                return RecognitionChecks.GeminiResult(new
                {
                    imageStatus = "single",
                    name = "Áo sơ mi trắng",
                    category = "top",
                    subcategory = "Áo sơ mi",
                    colors = new[] { "white" },
                    pattern = "solid",
                    fit = "regular",
                    details = new[] { "Cổ đức" },
                    styleTags = new[] { "thanh lịch" },
                    formality = "smart_casual",
                    weatherWeight = "light",
                    enLabel = "white regular button-up shirt smart casual",
                    lifeTags = new[] { "unisex", "breathable_hot" }
                });
            };
            using var client = app.CreateClient();
            using var form1 = RecognitionChecks.Image();
            using var ok = await client.PostAsync("/api/garment-recognition", form1);
            Expect(ok.StatusCode == HttpStatusCode.OK, "Recognition with formality/weatherWeight failed");
            var draft = await ok.Content.ReadFromJsonAsync<JsonElement>();
            Expect(draft.GetProperty("formality").GetString() == "smart_casual" &&
                draft.GetProperty("weatherWeight").GetString() == "light", "Wrong formality/weatherWeight returned");

            app.Reply = (_, _) => Task.FromResult(RecognitionChecks.GeminiResult(new
            {
                imageStatus = "multiple",
                name = "Nhiều món",
                category = "top",
                subcategory = (string?)null,
                colors = new[] { "white" },
                pattern = "solid",
                fit = "regular",
                details = Array.Empty<string>(),
                styleTags = Array.Empty<string>(),
                formality = "formal",
                weatherWeight = "heavy",
                enLabel = "multiple items",
                lifeTags = new[] { "unisex" }
            }));
            using var form2 = RecognitionChecks.Image();
            using var multiple = await client.PostAsync("/api/garment-recognition", form2);
            var multipleBody = await multiple.Content.ReadFromJsonAsync<JsonElement>();
            Expect(multiple.StatusCode == HttpStatusCode.OK &&
                multipleBody.GetProperty("formality").ValueKind == JsonValueKind.Null &&
                multipleBody.GetProperty("weatherWeight").ValueKind == JsonValueKind.Null &&
                multipleBody.GetProperty("lifeTags").GetArrayLength() == 0,
                "Non-single recognition retained metadata");

            var badCalls = 0;
            app.Reply = (_, _) =>
            {
                badCalls++;
                return Task.FromResult(RecognitionChecks.GeminiResult(new
                {
                    imageStatus = "single",
                    name = "Áo",
                    category = "top",
                    subcategory = (string?)null,
                    colors = new[] { "white" },
                    pattern = "solid",
                    fit = "regular",
                    details = Array.Empty<string>(),
                    styleTags = Array.Empty<string>(),
                    formality = "black_tie",
                    weatherWeight = "light",
                    enLabel = "white top",
                    lifeTags = Array.Empty<string>()
                }));
            };
            using var form3 = RecognitionChecks.Image();
            using var bad = await client.PostAsync("/api/garment-recognition", form3);
            Expect(bad.StatusCode == HttpStatusCode.BadGateway && badCalls == 1, "Invalid formality was accepted or retried");
        }));

        foreach (var (field, badValue) in new[] { ("formality", "party"), ("weatherWeight", "freezing") })
        {
            tests.Add(($"m2a outfit item rejects invalid {field} before calling providers", async () =>
            {
                using var app = new ApiFactory();
                app.Reply = (_, _) => throw new Exception("Invalid item metadata reached provider");
                var request = JsonSerializer.SerializeToNode(Samples.Outfit())!;
                request["items"]![0]![field] = badValue;
                using var client = app.CreateClient();
                using var response = await client.PostAsJsonAsync("/api/outfit-suggestions", request);
                Expect(response.StatusCode == HttpStatusCode.BadRequest, $"Expected 400 for invalid {field}, got {response.StatusCode}");
            }));
        }

        tests.Add(("m2a styleBadges normalizes, deduplicates, and filters raw English enum leaks", async () =>
        {
            using var app = new ApiFactory();
            app.Reply = async (message, ct) =>
            {
                if (message.RequestUri!.Host == "api.groq.com")
                {
                    var raw = await message.Content!.ReadAsStringAsync(ct);
                    if (raw.Contains("fashion_select_single", StringComparison.Ordinal))
                    {
                        return Samples.GroqContent(new
                        {
                            selected = new[]
                            {
                                new
                                {
                                    candidateIndex = 0,
                                    explanation = "Áo trắng phối quần đen và giày trắng gọn gàng.",
                                    styleBadges = new[] { " Tông trung tính ", "tông trung tính", "smart_casual", "Trơn tối giản" }
                                }
                            }
                        });
                    }
                    return await Samples.DefaultPipelineReply(
                        new HttpRequestMessage(HttpMethod.Post, message.RequestUri) { Content = new StringContent(raw, System.Text.Encoding.UTF8, "application/json") },
                        ct);
                }
                return await Samples.DefaultPipelineReply(message, ct);
            };

            using var client = app.CreateClient();
            using var response = await client.PostAsJsonAsync("/api/outfit-suggestions", Samples.Outfit());
            Expect(response.StatusCode == HttpStatusCode.OK, $"Expected 200, got {response.StatusCode}");
            var outfits = (await response.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("outfits");
            var firstBadges = outfits[0].GetProperty("styleBadges").EnumerateArray().Select(x => x.GetString()).ToArray();
            Expect(firstBadges.SequenceEqual(["Tông trung tính", "Trơn tối giản"]), $"Unexpected badges: {string.Join(",", firstBadges)}");
        }));

        tests.Add(("m2a styleMemory scores liked/favorite/avoided items and forwards memory to Python AI", async () =>
        {
            using var app = new ApiFactory();
            JsonElement? capturedPythonBody = null;
            app.Reply = async (message, ct) =>
            {
                if (message.RequestUri!.AbsolutePath == "/ai/recommend")
                {
                    capturedPythonBody = await message.Content!.ReadFromJsonAsync<JsonElement>(ct);
                    return Samples.FashionAiRecommendJson("single_top3");
                }
                return await Samples.DefaultPipelineReply(message, ct);
            };

            var request = JsonSerializer.SerializeToNode(Samples.Outfit())!;
            request["items"]![0]!["isFavorite"] = true;
            request["styleMemory"] = JsonSerializer.SerializeToNode(new
            {
                likedOutfits = new[] { new[] { "a1", "q1" } },
                preferredStyleTags = new[] { "tối giản" },
                preferredColors = new[] { "white" },
                avoidedItemIds = new[] { "q1" }
            });

            using var client = app.CreateClient();
            using var response = await client.PostAsJsonAsync("/api/outfit-suggestions", request);
            Expect(response.StatusCode == HttpStatusCode.OK, $"Expected 200, got {response.StatusCode}");
            Expect(capturedPythonBody is not null, "Python /ai/recommend was not called");
            var wardrobe = capturedPythonBody!.Value.GetProperty("wardrobe").EnumerateArray().ToArray();
            var a1Score = wardrobe.Single(x => x.GetProperty("id").GetString() == "a1").GetProperty("styleMemoryScore").GetDouble();
            var q1Score = wardrobe.Single(x => x.GetProperty("id").GetString() == "q1").GetProperty("styleMemoryScore").GetDouble();
            Expect(a1Score > 0.5 && q1Score < 0, $"Unexpected memory scores: a1={a1Score}, q1={q1Score}");
        }));

        foreach (var (name, memory) in new (string Name, object Memory)[]
        {
            ("too-short-liked", new { likedOutfits = new[] { new[] { "a1" } } }),
            ("duplicate-liked-id", new { likedOutfits = new[] { new[] { "a1", "a1" } } }),
            ("too-many-liked", new { likedOutfits = Enumerable.Range(0, 11).Select(_ => new[] { "a1", "q1" }).ToArray() }),
            ("invalid-preferred-color", new { preferredColors = new[] { "neon" } }),
            ("blank-style-tag", new { preferredStyleTags = new[] { "  " } }),
            ("long-style-tag", new { preferredStyleTags = new[] { new string('t', 41) } }),
            ("too-many-avoided", new { avoidedItemIds = Enumerable.Range(0, 21).Select(i => $"id{i}").ToArray() })
        })
        {
            tests.Add(($"m2a styleMemory rejects invalid input: {name}", async () =>
            {
                using var app = new ApiFactory();
                app.Reply = (_, _) => throw new Exception("Invalid styleMemory reached provider");
                var request = JsonSerializer.SerializeToNode(Samples.Outfit())!;
                request["styleMemory"] = JsonSerializer.SerializeToNode(memory);
                using var client = app.CreateClient();
                using var response = await client.PostAsJsonAsync("/api/outfit-suggestions", request);
                Expect(response.StatusCode == HttpStatusCode.BadRequest, $"Expected 400 for {name}, got {response.StatusCode}");
            }));
        }

        tests.Add(("m2a quick suggest forwards 4-metric weather, pinnedItemIds, genderPreference, and lastWornDays to Python AI", async () =>
        {
            using var app = new ApiFactory();
            var todayStr = DateTime.UtcNow.ToString("yyyy-MM-dd");
            JsonElement? capturedPython = null;
            app.Reply = async (req, ct) =>
            {
                if (req.RequestUri!.Host == "api.open-meteo.com")
                {
                    return new HttpResponseMessage(HttpStatusCode.OK)
                    {
                        Content = JsonContent.Create(new
                        {
                            daily = new
                            {
                                time = new[] { todayStr },
                                weather_code = new[] { 0 },
                                temperature_2m_min = new[] { 25.0 },
                                temperature_2m_max = new[] { 34.0 },
                                precipitation_probability_max = new[] { 10 },
                                uv_index_max = new[] { 10.0 }
                            }
                        })
                    };
                }
                if (req.RequestUri.AbsolutePath == "/ai/recommend")
                {
                    capturedPython = await req.Content!.ReadFromJsonAsync<JsonElement>(ct);
                    return Samples.FashionAiRecommendJson("single_top3");
                }
                return await Samples.DefaultPipelineReply(req, ct);
            };

            var reqBody = JsonSerializer.SerializeToNode(new
            {
                occasion = "date",
                location = new { latitude = 10.77, longitude = 106.70 },
                anchorItemIds = new[] { "a1" },
                styleMemory = new { genderPreference = "men" },
                items = new object[]
                {
                    new { itemId = "a1", name = "Áo sơ mi trắng", category = "top", colors = new[] { "white" }, wearCount = 0 },
                    new { itemId = "q1", name = "Quần tây đen", category = "pants", colors = new[] { "black" }, lastWornAt = DateTimeOffset.UtcNow.AddDays(-1) },
                    new { itemId = "g1", name = "Giày sneaker trắng", category = "shoes", colors = new[] { "white" } }
                },
                excludedOutfits = Array.Empty<string[]>()
            })!;

            using var client = app.CreateClient();
            using var resp = await client.PostAsJsonAsync("/api/outfit-suggestions", reqBody);
            Expect(resp.StatusCode == HttpStatusCode.OK, $"Expected 200, got {resp.StatusCode}: {await resp.Content.ReadAsStringAsync()}");
            Expect(capturedPython is not null, "Python /ai/recommend not called");
            var day = capturedPython!.Value.GetProperty("days")[0];
            Expect(day.GetProperty("weather").GetProperty("uvMax").GetDouble() == 10.0, "Missing uvMax=10");
            Expect(day.GetProperty("weather").GetProperty("tempMaxC").GetDouble() == 34.0, "Missing tempMaxC=34");
            Expect(day.GetProperty("pinnedItemIds")[0].GetString() == "a1", "Missing pinnedItemIds=a1");
            var a1Days = capturedPython.Value.GetProperty("wardrobe").EnumerateArray()
                .Single(x => x.GetProperty("id").GetString() == "a1").GetProperty("lastWornDays").GetInt32();
            Expect(a1Days == 20, $"Expected lastWornDays=20 for never-worn item, got {a1Days}");
        }));

        tests.Add(("m2a quick suggest rejects conflicting anchorItemIds with 422 before calling LLM", async () =>
        {
            using var app = new ApiFactory();
            app.Reply = (_, _) => throw new Exception("Conflicting anchors should not call LLM");
            var reqBody = JsonSerializer.SerializeToNode(new
            {
                occasion = "casual",
                anchorItemIds = new[] { "a1", "a2" },
                items = new object[]
                {
                    new { itemId = "a1", name = "Áo 1", category = "top", colors = new[] { "white" } },
                    new { itemId = "a2", name = "Áo 2", category = "top", colors = new[] { "black" } },
                    new { itemId = "q1", name = "Quần 1", category = "pants", colors = new[] { "black" } }
                },
                excludedOutfits = Array.Empty<string[]>()
            })!;

            using var client = app.CreateClient();
            using var resp = await client.PostAsJsonAsync("/api/outfit-suggestions", reqBody);
            Expect(resp.StatusCode == HttpStatusCode.UnprocessableEntity, $"Expected 422 for two top anchors, got {resp.StatusCode}");
        }));
    }

    private static void Expect(bool condition, string message)
    {
        if (!condition) throw new Exception(message);
    }
}
