using System.Net;
using System.Net.Http.Json;
using System.Text.Json;
using System.Text.Json.Nodes;
using ClosetMind.Application.Models;

internal static class M2aChecks
{
    public static void Add(List<(string Name, Func<Task> Run)> tests)
    {
        tests.Add(("m2a playbook sends coreRules and only the selected stylePreset to Groq", async () =>
        {
            using var app = new ApiFactory();
            app.Reply = async (message, ct) =>
            {
                var payload = await message.Content!.ReadFromJsonAsync<JsonElement>(ct);
                var userJson = payload.GetProperty("messages")[1].GetProperty("content").GetString()!;
                using var input = JsonDocument.Parse(userJson);
                var root = input.RootElement;
                Expect(root.GetProperty("stylePreset").GetString() == "old_money", "Wrong stylePreset sent");
                var pb = root.GetProperty("fashionPlaybook");
                var core = pb.GetProperty("coreRules");
                Expect(!string.IsNullOrWhiteSpace(core.GetProperty("color").GetString()) &&
                    !string.IsNullOrWhiteSpace(core.GetProperty("proportion").GetString()) &&
                    !string.IsNullOrWhiteSpace(core.GetProperty("pattern").GetString()) &&
                    !string.IsNullOrWhiteSpace(core.GetProperty("formalityAndWeather").GetString()),
                    "Missing coreRules fields");
                var selected = pb.GetProperty("selectedPreset");
                Expect(selected.GetProperty("labelVi").GetString() == "Cổ điển tinh tế", "Wrong selectedPreset label");
                Expect(!userJson.Contains("Đường phố năng động", StringComparison.Ordinal), "Unselected preset leaked into prompt");
                return Samples.GroqContent(new
                {
                    outfits = new[]
                    {
                        new
                        {
                            itemIds = new[] { "a1", "q1", "g1" },
                            explanation = "Áo trắng kết hợp quần đen và giày trắng tạo bảng màu trung tính gọn gàng.",
                            styleBadges = new[] { "Tông trung tính", "Trơn tối giản" }
                        }
                    }
                });
            };

            var request = JsonSerializer.SerializeToNode(Samples.Outfit())!;
            request["stylePreset"] = "old_money";
            using var client = app.CreateClient();
            using var response = await client.PostAsJsonAsync("/api/outfit-suggestions", request);
            Expect(response.StatusCode == HttpStatusCode.OK, $"Expected 200, got {response.StatusCode}: {await response.Content.ReadAsStringAsync()}");
            var body = await response.Content.ReadFromJsonAsync<JsonElement>();
            var badges = body.GetProperty("outfits")[0].GetProperty("styleBadges").EnumerateArray().Select(x => x.GetString()).ToArray();
            Expect(badges.SequenceEqual(["Tông trung tính", "Trơn tối giản"]), "Missing or altered styleBadges");
        }));

        tests.Add(("m2a playbook defaults to auto when stylePreset is omitted and rejects invalid preset", async () =>
        {
            using var app = new ApiFactory();
            var calls = 0;
            app.Reply = async (message, ct) =>
            {
                calls++;
                var payload = await message.Content!.ReadFromJsonAsync<JsonElement>(ct);
                using var input = JsonDocument.Parse(payload.GetProperty("messages")[1].GetProperty("content").GetString()!);
                Expect(input.RootElement.GetProperty("stylePreset").GetString() == "auto", "Default stylePreset was not auto");
                return Samples.GroqResult(["a1", "q1", "g1"]);
            };

            using var client = app.CreateClient();
            using var okResponse = await client.PostAsJsonAsync("/api/outfit-suggestions", Samples.Outfit());
            Expect(okResponse.StatusCode == HttpStatusCode.OK && calls == 1, "Omitted stylePreset failed");

            var invalid = JsonSerializer.SerializeToNode(Samples.Outfit())!;
            invalid["stylePreset"] = "gothic";
            using var badResponse = await client.PostAsJsonAsync("/api/outfit-suggestions", invalid);
            Expect(badResponse.StatusCode == HttpStatusCode.BadRequest && calls == 1, "Invalid stylePreset reached Groq");
            Expect(badResponse.Content.Headers.ContentType?.MediaType == "application/problem+json", "Expected ProblemDetails");
        }));

        tests.Add(("m2a switching stylePreset keeps existing confirmationToken valid", async () =>
        {
            using var app = new ApiFactory();
            using var client = app.CreateClient();
            var request = JsonSerializer.SerializeToNode(Samples.Outfit())!;
            request["preferences"] = "không mặc đồ dày";
            request["items"]![0]!["weatherWeight"] = "light";
            request["items"]![1]!["weatherWeight"] = "medium";
            request["items"]![2]!["weatherWeight"] = "light";

            app.Reply = (_, _) => Task.FromResult(Samples.GroqContent(new
            {
                rules = new[] { new { mode = "exclude", category = "all", field = "weatherWeight", value = "heavy" } },
                softPreferences = "",
                unresolved = Array.Empty<string>()
            }));
            using var analysis = await client.PostAsJsonAsync("/api/outfit-suggestions/preferences", request);
            Expect(analysis.StatusCode == HttpStatusCode.OK, "Preference analysis failed");
            var analysisBody = await analysis.Content.ReadFromJsonAsync<JsonElement>();
            Expect(analysisBody.GetProperty("conditions")[0].GetString()!.Contains("Độ dày dày ấm"), "Missing weatherWeight Vietnamese condition");
            request["confirmationToken"] = analysisBody.GetProperty("confirmationToken").GetString();
            request["stylePreset"] = "minimalist";

            app.Reply = (_, _) => Task.FromResult(Samples.GroqResult(["a1", "q1", "g1"]));
            using var suggest = await client.PostAsJsonAsync("/api/outfit-suggestions", request);
            Expect(suggest.StatusCode == HttpStatusCode.OK, $"Switching stylePreset broke confirmationToken: {await suggest.Content.ReadAsStringAsync()}");
        }));

        tests.Add(("m2a recognition schema and parser support formality and weatherWeight including null and invalid values", async () =>
        {
            using var app = new ApiFactory();
            app.Reply = async (req, ct) =>
            {
                var body = await req.Content!.ReadFromJsonAsync<JsonElement>(ct);
                var schema = body.GetProperty("generationConfig").GetProperty("responseJsonSchema");
                var required = schema.GetProperty("required").EnumerateArray().Select(x => x.GetString()).ToArray();
                Expect(required.Contains("formality") && required.Contains("weatherWeight"), "Recognition schema missing new fields");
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
                    weatherWeight = "light"
                });
            };
            using var client = app.CreateClient();
            using var form1 = RecognitionChecks.Image();
            using var ok = await client.PostAsync("/api/garment-recognition", form1);
            Expect(ok.StatusCode == HttpStatusCode.OK, "Recognition with formality/weatherWeight failed");
            var draft = await ok.Content.ReadFromJsonAsync<JsonElement>();
            Expect(draft.GetProperty("formality").GetString() == "smart_casual" &&
                draft.GetProperty("weatherWeight").GetString() == "light", "Wrong formality/weatherWeight returned");

            // Non-single clears formality and weatherWeight even if model sent values.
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
                weatherWeight = "heavy"
            }));
            using var form2 = RecognitionChecks.Image();
            using var multiple = await client.PostAsync("/api/garment-recognition", form2);
            var multipleBody = await multiple.Content.ReadFromJsonAsync<JsonElement>();
            Expect(multiple.StatusCode == HttpStatusCode.OK &&
                multipleBody.GetProperty("formality").ValueKind == JsonValueKind.Null &&
                multipleBody.GetProperty("weatherWeight").ValueKind == JsonValueKind.Null,
                "Non-single recognition retained formality/weatherWeight");

            // Invalid catalog value returns 502 without fallback.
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
                    weatherWeight = "light"
                }));
            };
            using var form3 = RecognitionChecks.Image();
            using var bad = await client.PostAsync("/api/garment-recognition", form3);
            Expect(bad.StatusCode == HttpStatusCode.BadGateway && badCalls == 1, "Invalid formality was accepted or retried");
        }));

        foreach (var (field, badValue) in new[] { ("formality", "party"), ("weatherWeight", "freezing") })
        {
            tests.Add(($"m2a outfit item rejects invalid {field} before calling Groq", async () =>
            {
                using var app = new ApiFactory();
                app.Reply = (_, _) => throw new Exception("Invalid item metadata reached Groq");
                var request = JsonSerializer.SerializeToNode(Samples.Outfit())!;
                request["items"]![0]![field] = badValue;
                using var client = app.CreateClient();
                using var response = await client.PostAsJsonAsync("/api/outfit-suggestions", request);
                Expect(response.StatusCode == HttpStatusCode.BadRequest, $"Expected 400 for invalid {field}, got {response.StatusCode}");
            }));
        }

        tests.Add(("m2a preferences enforce formality and weatherWeight rules and report missing metadata", async () =>
        {
            using var app = new ApiFactory();
            using var client = app.CreateClient();
            var request = JsonSerializer.SerializeToNode(new
            {
                occasion = "work",
                preferences = "phải mặc trang trọng và không mặc đồ dày",
                items = new object[]
                {
                    new { itemId = "a1", name = "Áo sơ mi", category = "top", colors = new[] { "white" }, formality = "formal", weatherWeight = "light" },
                    new { itemId = "a2", name = "Áo len dày", category = "top", colors = new[] { "brown" }, formality = "formal", weatherWeight = "heavy" },
                    new { itemId = "a3", name = "Áo cũ thiếu metadata", category = "top", colors = new[] { "black" } },
                    new { itemId = "q1", name = "Quần tây", category = "pants", colors = new[] { "black" }, formality = "formal", weatherWeight = "medium" }
                }
            })!;

            app.Reply = async (message, ct) =>
            {
                var payload = await message.Content!.ReadFromJsonAsync<JsonElement>(ct);
                var fieldEnum = payload.GetProperty("response_format").GetProperty("json_schema").GetProperty("schema")
                    .GetProperty("properties").GetProperty("rules").GetProperty("items").GetProperty("properties")
                    .GetProperty("field").GetProperty("enum").EnumerateArray().Select(x => x.GetString()).ToArray();
                Expect(fieldEnum.Contains("formality") && fieldEnum.Contains("weatherWeight"), "Preference schema missing formality/weatherWeight");
                return Samples.GroqContent(new
                {
                    rules = new[]
                    {
                        new { mode = "require", category = "all", field = "formality", value = "formal" },
                        new { mode = "exclude", category = "all", field = "weatherWeight", value = "heavy" }
                    },
                    softPreferences = "",
                    unresolved = Array.Empty<string>()
                });
            };
            using var analysis = await client.PostAsJsonAsync("/api/outfit-suggestions/preferences", request);
            Expect(analysis.StatusCode == HttpStatusCode.OK, "Preference analysis failed");
            var analysisBody = await analysis.Content.ReadFromJsonAsync<JsonElement>();
            request["confirmationToken"] = analysisBody.GetProperty("confirmationToken").GetString();

            app.Reply = async (message, ct) =>
            {
                var payload = await message.Content!.ReadFromJsonAsync<JsonElement>(ct);
                using var input = JsonDocument.Parse(payload.GetProperty("messages")[1].GetProperty("content").GetString()!);
                var sentIds = input.RootElement.GetProperty("items").EnumerateArray().Select(x => x.GetProperty("itemId").GetString()).ToArray();
                Expect(sentIds.SequenceEqual(["a1", "q1"]), $"Unexpected eligible items: {string.Join(',', sentIds)}");
                return Samples.GroqContent(new
                {
                    outfits = new[]
                    {
                        new { itemIds = new[] { "a2", "q1" }, explanation = "Vi phạm đồ dày.", styleBadges = new[] { "Lịch sự" } },
                        new { itemIds = new[] { "a1", "q1" }, explanation = "Bộ trắng đen trang trọng.", styleBadges = new[] { "Đúng độ trang trọng", "Tông trung tính" } }
                    }
                });
            };
            using var suggest = await client.PostAsJsonAsync("/api/outfit-suggestions", request);
            Expect(suggest.StatusCode == HttpStatusCode.OK, "Suggestion failed");
            var body = await suggest.Content.ReadFromJsonAsync<JsonElement>();
            Expect(body.GetProperty("outfits").GetArrayLength() == 1 &&
                body.GetProperty("outfits")[0].GetProperty("itemIds")[0].GetString() == "a1", "Rule violation escaped");
            Expect(body.GetProperty("notice").GetString()!.Contains("1 món"), "Missing-metadata notice not reported");
        }));

        tests.Add(("m2a suggestion strict schema includes styleBadges and normalizes/validates badges", async () =>
        {
            using var app = new ApiFactory();
            app.Reply = async (message, ct) =>
            {
                var payload = await message.Content!.ReadFromJsonAsync<JsonElement>(ct);
                var outfitSchema = payload.GetProperty("response_format").GetProperty("json_schema").GetProperty("schema")
                    .GetProperty("properties").GetProperty("outfits").GetProperty("items");
                var required = outfitSchema.GetProperty("required").EnumerateArray().Select(x => x.GetString()).ToArray();
                Expect(required.Contains("styleBadges"), "Strict outfit schema missing styleBadges");

                return Samples.GroqContent(new
                {
                    outfits = new object[]
                    {
                        new { itemIds = new[] { "a1", "q1", "g1" }, explanation = "Sai null.", styleBadges = (object?)null },
                        new { itemIds = new[] { "a1", "q1", "g1" }, explanation = "Sai kiểu.", styleBadges = 42 },
                        new { itemIds = new[] { "a1", "q1", "g1" }, explanation = "Badge rỗng.", styleBadges = new[] { "   " } },
                        new { itemIds = new[] { "a1", "q1", "g1" }, explanation = "Quá 40 ký tự.", styleBadges = new[] { new string('A', 41) } },
                        new { itemIds = new[] { "a1", "q1", "g1" }, explanation = "Quá 3 thẻ.", styleBadges = new[] { "Một", "Hai", "Ba", "Bốn" } },
                        new { itemIds = new[] { "a1", "q1", "g1" }, explanation = "Hợp lệ trùng lặp nhẹ.", styleBadges = new[] { " Tông trung tính ", "tông trung tính", "Trơn tối giản" } },
                        new { itemIds = new[] { "a2", "q1", "g1" }, explanation = "Bộ ít metadata.", styleBadges = Array.Empty<string>() }
                    }
                });
            };

            var request = JsonSerializer.SerializeToNode(Samples.Outfit())!;
            ((JsonArray)request["items"]!).Add(JsonSerializer.SerializeToNode(new { itemId = "a2", name = "Áo xám", category = "top" }));
            using var client = app.CreateClient();
            using var response = await client.PostAsJsonAsync("/api/outfit-suggestions", request);
            Expect(response.StatusCode == HttpStatusCode.OK, $"Expected 200, got {response.StatusCode}");
            var outfits = (await response.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("outfits");
            Expect(outfits.GetArrayLength() == 2, "Expected 2 valid outfits after skipping bad badge entries");
            var firstBadges = outfits[0].GetProperty("styleBadges").EnumerateArray().Select(x => x.GetString()).ToArray();
            Expect(firstBadges.SequenceEqual(["Tông trung tính", "Trơn tối giản"]), "Badges were not trimmed and deduplicated");
            Expect(outfits[1].GetProperty("styleBadges").GetArrayLength() == 0, "Empty styleBadges array should be allowed");
        }));

        tests.Add(("m2a styleMemory filters stale IDs, keeps soft avoidance, and never overrides mandatory rules", async () =>
        {
            using var app = new ApiFactory();
            app.Reply = async (message, ct) =>
            {
                var payload = await message.Content!.ReadFromJsonAsync<JsonElement>(ct);
                using var input = JsonDocument.Parse(payload.GetProperty("messages")[1].GetProperty("content").GetString()!);
                var memory = input.RootElement.GetProperty("styleMemory");
                var liked = memory.GetProperty("likedOutfits").EnumerateArray().ToArray();
                Expect(liked.Length == 1 && liked[0].EnumerateArray().Select(x => x.GetString()).SequenceEqual(["a1", "q1"]),
                    "Stale liked outfit IDs were not filtered properly");
                var avoided = memory.GetProperty("avoidedItemIds").EnumerateArray().Select(x => x.GetString()).ToArray();
                Expect(avoided.SequenceEqual(["a1"]), "Stale avoidedItemIds were not filtered");
                var colors = memory.GetProperty("preferredColors").EnumerateArray().Select(x => x.GetString()).ToArray();
                Expect(colors.SequenceEqual(["white"]), "Preferred colors were not filtered/deduplicated");
                var tags = memory.GetProperty("preferredStyleTags").EnumerateArray().Select(x => x.GetString()).ToArray();
                Expect(tags.SequenceEqual(["tối giản"]), "Preferred styleTags were not trimmed/deduplicated");
                // Soft avoidance: even if a1 is in avoidedItemIds, small wardrobe can still return it.
                return Samples.GroqContent(new
                {
                    outfits = new[]
                    {
                        new { itemIds = new[] { "a1", "q1", "g1" }, explanation = "Bộ trắng đen tối giản.", styleBadges = new[] { "Tông trung tính" } }
                    }
                });
            };

            var request = JsonSerializer.SerializeToNode(Samples.Outfit())!;
            request["styleMemory"] = JsonSerializer.SerializeToNode(new
            {
                likedOutfits = new[]
                {
                    new[] { "a1", "q1", "deleted_item" },
                    new[] { "deleted_1", "deleted_2" }
                },
                preferredStyleTags = new[] { " tối giản ", "Tối Giản" },
                preferredColors = new[] { "white", "other", "white" },
                avoidedItemIds = new[] { "a1", "deleted_item" }
            });

            using var client = app.CreateClient();
            using var response = await client.PostAsJsonAsync("/api/outfit-suggestions", request);
            Expect(response.StatusCode == HttpStatusCode.OK, $"Soft avoidance rejected valid outfit: {await response.Content.ReadAsStringAsync()}");
            var outfits = (await response.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("outfits");
            Expect(outfits.GetArrayLength() == 1 && outfits[0].GetProperty("itemIds")[0].GetString() == "a1",
                "Soft-avoided item was hard-blocked");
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
                app.Reply = (_, _) => throw new Exception("Invalid styleMemory reached Groq");
                var request = JsonSerializer.SerializeToNode(Samples.Outfit())!;
                request["styleMemory"] = JsonSerializer.SerializeToNode(memory);
                using var client = app.CreateClient();
                using var response = await client.PostAsJsonAsync("/api/outfit-suggestions", request);
                Expect(response.StatusCode == HttpStatusCode.BadRequest, $"Expected 400 for {name}, got {response.StatusCode}");
            }));
        }

        tests.Add(("m2a quick suggest supports new occasions, today weather, genderPreference, anchorItemIds, and wear history", async () =>
        {
            using var app = new ApiFactory();
            var todayStr = DateTime.UtcNow.ToString("yyyy-MM-dd");
            string? capturedUser = null;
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
                var payload = await req.Content!.ReadFromJsonAsync<JsonElement>(ct);
                capturedUser = payload.GetProperty("messages")[1].GetProperty("content").GetString();
                return Samples.GroqContent(new
                {
                    strategy = "Giữ áo trắng ghim sẵn, phối quần đen cho buổi hẹn hò trời nắng.",
                    outfits = new[]
                    {
                        new { itemIds = new[] { "a1", "q1", "g1" }, explanation = "Áo trắng chống nước thoáng mát phối quần đen.", styleBadges = new[] { "Hẹn hò" } }
                    }
                });
            };

            var reqBody = JsonSerializer.SerializeToNode(new
            {
                occasion = "date",
                location = new { latitude = 10.77, longitude = 106.70 },
                anchorItemIds = new[] { "a1" },
                styleMemory = new { genderPreference = "men" },
                items = new object[]
                {
                    new { itemId = "a1", name = "Áo sơ mi trắng", category = "top", colors = new[] { "white" }, occasions = new[] { "date", "cultural" }, isFavorite = true, wearCount = 0 },
                    new { itemId = "q1", name = "Quần tây đen", category = "pants", colors = new[] { "black" }, occasions = new[] { "date", "work" }, lastWornAt = DateTimeOffset.UtcNow.AddDays(-1) },
                    new { itemId = "g1", name = "Giày sneaker trắng", category = "shoes", colors = new[] { "white" } },
                    new { itemId = "v1", name = "Váy liền hoa", category = "dress", colors = new[] { "pink" } }
                },
                excludedOutfits = Array.Empty<string[]>()
            })!;

            using var client = app.CreateClient();
            using var resp = await client.PostAsJsonAsync("/api/outfit-suggestions", reqBody);
            Expect(resp.StatusCode == HttpStatusCode.OK, $"Expected 200, got {resp.StatusCode}: {await resp.Content.ReadAsStringAsync()}");
            var body = await resp.Content.ReadFromJsonAsync<JsonElement>();
            var explanation = body.GetProperty("outfits")[0].GetProperty("explanation").GetString()!;
            Expect(!explanation.Contains("chống nước", StringComparison.OrdinalIgnoreCase), "Fabricated claim was not rewritten by grounding check");
            Expect(capturedUser is not null && capturedUser.Contains("\"uvIndexMax\":10", StringComparison.Ordinal) &&
                   capturedUser.Contains("underworn", StringComparison.Ordinal) && !capturedUser.Contains("\"v1\""),
                "Missing expected weather/wear/gender context in Quick Suggest prompt");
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
