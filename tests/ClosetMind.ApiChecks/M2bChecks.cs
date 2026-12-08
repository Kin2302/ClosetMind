using System.Net;
using System.Net.Http.Json;
using System.Text.Json;
using System.Text.Json.Nodes;

internal static class M2bChecks
{
    public static void Add(List<(string Name, Func<Task> Run)> tests)
    {
        tests.Add(("m2b weekly generates 3-day plan with Open-Meteo weather and caches nearby requests", async () =>
        {
            using var app = new ApiFactory();
            var weatherCalls = 0;
            var groqCalls = 0;
            app.Reply = async (message, ct) =>
            {
                if (message.RequestUri!.Host == "api.open-meteo.com")
                {
                    weatherCalls++;
                    return OpenMeteoResult();
                }
                groqCalls++;
                var payload = await message.Content!.ReadFromJsonAsync<JsonElement>(ct);
                using var input = JsonDocument.Parse(payload.GetProperty("messages")[1].GetProperty("content").GetString()!);
                var days = input.RootElement.GetProperty("days");
                Expect(days.GetArrayLength() == 3, "Expected 3 days sent to Groq");
                Expect(days[1].GetProperty("weather").GetProperty("conditionCode").GetString() == "rain", "Weather did not reach Groq prompt");
                Expect(input.RootElement.GetProperty("stylePreset").GetString() == "smart_casual", "Missing stylePreset");
                return Samples.GroqContent(new
                {
                    days = new[]
                    {
                        new { date = "2026-11-23", itemIds = new[] { "a1", "q1", "g1" }, explanation = "Bộ trắng đen gọn gàng cho thứ Hai trời quang.", styleBadges = new[] { "Tông trung tính" } },
                        new { date = "2026-11-24", itemIds = new[] { "a2", "q2", "g1", "c1" }, explanation = "Áo xanh phối quần be thêm áo khoác cho ngày mưa.", styleBadges = new[] { "Hợp trời mưa" } },
                        new { date = "2026-11-25", itemIds = new[] { "a3", "q3", "g1" }, explanation = "Áo xám phối quần đen cho thứ Tư nhiều mây.", styleBadges = new[] { "Tối giản" } }
                    }
                });
            };

            using var client = app.CreateClient();
            var req1 = WeeklyRequest(withLocation: true);
            using var res1 = await client.PostAsJsonAsync("/api/weekly-outfits", req1);
            Expect(res1.StatusCode == HttpStatusCode.OK, $"Expected 200, got {res1.StatusCode}: {await res1.Content.ReadAsStringAsync()}");
            var body1 = await res1.Content.ReadFromJsonAsync<JsonElement>();
            Expect(body1.GetProperty("status").GetString() == "ok" && body1.GetProperty("notice").ValueKind == JsonValueKind.Null, "Unexpected notice on clean plan");
            var outDays = body1.GetProperty("days");
            Expect(outDays.GetArrayLength() == 3, "Expected 3 days in response");
            Expect(outDays[0].GetProperty("weather").GetProperty("conditionVi").GetString() == "Trời quang", "Wrong WMO mapping for day 1");
            Expect(outDays[1].GetProperty("weather").GetProperty("conditionCode").GetString() == "rain", "Wrong WMO mapping for day 2");
            // Reusing shoes (g1) across adjacent days must NOT count as a primary garment repeat.
            Expect(!outDays[0].GetProperty("hasAdjacentRepeat").GetBoolean() &&
                !outDays[1].GetProperty("hasAdjacentRepeat").GetBoolean() &&
                !outDays[2].GetProperty("hasAdjacentRepeat").GetBoolean(), "Shoes reuse was wrongly flagged as primary repeat");

            // Nearby coordinates round to the same 0.01° key and must hit IMemoryCache.
            var req2 = WeeklyRequest(withLocation: true);
            req2["location"]!["latitude"] = 10.774;
            req2["location"]!["longitude"] = 106.701;
            using var res2 = await client.PostAsJsonAsync("/api/weekly-outfits", req2);
            Expect(res2.StatusCode == HttpStatusCode.OK, "Cached weather request failed");
            Expect(weatherCalls == 1 && groqCalls == 4, $"Weather cache missed (weatherCalls={weatherCalls}, groqCalls={groqCalls})");
        }));

        foreach (var failure in new[] { "503", "timeout", "bad-json" })
        {
            tests.Add(($"m2b weekly degrades gracefully when Open-Meteo fails: {failure}", async () =>
            {
                using var app = new ApiFactory { WeatherTimeoutSeconds = 1 };
                app.Reply = async (message, ct) =>
                {
                    if (message.RequestUri!.Host == "api.open-meteo.com")
                    {
                        if (failure == "timeout") await Task.Delay(Timeout.Infinite, ct);
                        if (failure == "503") return new HttpResponseMessage(HttpStatusCode.ServiceUnavailable) { Content = new StringContent("PRIVATE_OPENMETEO_ERROR") };
                        return new HttpResponseMessage(HttpStatusCode.OK) { Content = new StringContent("{bad-json") };
                    }
                    return Samples.GroqContent(new
                    {
                        days = new[]
                        {
                            new { date = "2026-11-23", itemIds = new[] { "a1", "q1" }, explanation = "Bộ 1.", styleBadges = Array.Empty<string>() },
                            new { date = "2026-11-24", itemIds = new[] { "a2", "q2" }, explanation = "Bộ 2.", styleBadges = Array.Empty<string>() },
                            new { date = "2026-11-25", itemIds = new[] { "a3", "q3" }, explanation = "Bộ 3.", styleBadges = Array.Empty<string>() }
                        }
                    });
                };

                using var client = app.CreateClient();
                using var response = await client.PostAsJsonAsync("/api/weekly-outfits", WeeklyRequest(withLocation: true));
                var text = await response.Content.ReadAsStringAsync();
                Expect(response.StatusCode == HttpStatusCode.OK, $"Weather failure broke weekly plan: {text}");
                Expect(!text.Contains("PRIVATE_OPENMETEO_ERROR"), "Leaked Open-Meteo error body");
                using var body = JsonDocument.Parse(text);
                Expect(body.RootElement.GetProperty("days")[0].GetProperty("weather").ValueKind == JsonValueKind.Null, "Expected null weather");
                Expect(body.RootElement.GetProperty("notice").GetString()!.Contains("thời tiết"), "Missing weather degrade notice");
            }));
        }

        tests.Add(("m2b weekly resolves adjacent primary repeat via safe same-occasion swap without breaking explanations", async () =>
        {
            using var app = new ApiFactory();
            app.Reply = (message, _) =>
            {
                Expect(message.RequestUri!.Host == "api.groq.com", "Open-Meteo should not be called without location");
                // Day 1 & Day 2 both use a1; Day 3 uses a2+q3. All 3 days are occasion=work with no weather.
                // Swapping Day 2 and Day 3 eliminates the adjacent repeat cleanly!
                return Task.FromResult(Samples.GroqContent(new
                {
                    days = new[]
                    {
                        new { date = "2026-11-23", itemIds = new[] { "a1", "q1" }, explanation = "Bộ a1-q1.", styleBadges = new[] { "Tông trung tính" } },
                        new { date = "2026-11-24", itemIds = new[] { "a1", "q2" }, explanation = "Bộ a1-q2.", styleBadges = new[] { "Tông sáng" } },
                        new { date = "2026-11-25", itemIds = new[] { "a2", "q3" }, explanation = "Bộ a2-q3.", styleBadges = new[] { "Tối giản" } }
                    }
                }));
            };

            var req = WeeklyRequest(withLocation: false);
            foreach (var day in (JsonArray)req["days"]!) day!["occasion"] = "work";

            using var client = app.CreateClient();
            using var response = await client.PostAsJsonAsync("/api/weekly-outfits", req);
            Expect(response.StatusCode == HttpStatusCode.OK, "Weekly swap post-check failed");
            var body = await response.Content.ReadFromJsonAsync<JsonElement>();
            var days = body.GetProperty("days");
            Expect(!days[0].GetProperty("hasAdjacentRepeat").GetBoolean() &&
                !days[1].GetProperty("hasAdjacentRepeat").GetBoolean() &&
                !days[2].GetProperty("hasAdjacentRepeat").GetBoolean(), "Adjacent repeat was not resolved by safe swap");
            Expect(days[1].GetProperty("itemIds")[0].GetString() == "a2" &&
                days[1].GetProperty("explanation").GetString() == "Bộ a2-q3.", "Explanation became mismatched after swap");
            Expect(days[2].GetProperty("itemIds")[0].GetString() == "a1" &&
                days[2].GetProperty("explanation").GetString() == "Bộ a1-q2.", "Day 3 outfit/explanation mismatch");
        }));

        tests.Add(("m2b weekly flags unavoidable adjacent repeat with transparent notice on small wardrobe", async () =>
        {
            using var app = new ApiFactory();
            app.Reply = (_, _) => Task.FromResult(Samples.GroqContent(new
            {
                days = new[]
                {
                    new { date = "2026-11-23", itemIds = new[] { "a1", "q1" }, explanation = "Bộ 1.", styleBadges = Array.Empty<string>() },
                    new { date = "2026-11-24", itemIds = new[] { "a1", "q1" }, explanation = "Bộ 2.", styleBadges = Array.Empty<string>() },
                    new { date = "2026-11-25", itemIds = new[] { "a1", "q1" }, explanation = "Bộ 3.", styleBadges = Array.Empty<string>() }
                }
            }));

            var req = WeeklyRequest(withLocation: false);
            req["items"] = JsonSerializer.SerializeToNode(new[]
            {
                new { itemId = "a1", name = "Áo trắng", category = "top", colors = new[] { "white" } },
                new { itemId = "q1", name = "Quần đen", category = "pants", colors = new[] { "black" } }
            });
            using var client = app.CreateClient();
            using var response = await client.PostAsJsonAsync("/api/weekly-outfits", req);
            Expect(response.StatusCode == HttpStatusCode.OK, "Small wardrobe weekly failed");
            var body = await response.Content.ReadFromJsonAsync<JsonElement>();
            var days = body.GetProperty("days");
            Expect(!days[0].GetProperty("hasAdjacentRepeat").GetBoolean() &&
                days[1].GetProperty("hasAdjacentRepeat").GetBoolean() &&
                days[2].GetProperty("hasAdjacentRepeat").GetBoolean(), "Repeat flags not set");
            Expect(body.GetProperty("notice").GetString()!.Contains("món chính"), "Missing adjacent repeat notice");
        }));

        tests.Add(("m2b swap-day excludes current outfit, avoids adjacent primary items, and attaches weather", async () =>
        {
            using var app = new ApiFactory();
            app.Reply = async (message, ct) =>
            {
                if (message.RequestUri!.Host == "api.open-meteo.com") return OpenMeteoResult();
                var payload = await message.Content!.ReadFromJsonAsync<JsonElement>(ct);
                using var input = JsonDocument.Parse(payload.GetProperty("messages")[1].GetProperty("content").GetString()!);
                var adj = input.RootElement.GetProperty("adjacentDayPrimaryItemIds").EnumerateArray().Select(x => x.GetString()).ToArray();
                Expect(adj.Contains("a2") && adj.Contains("q2") && !adj.Contains("g1"), "Adjacent primary items wrongly included shoes or missed primary items");
                return Samples.GroqContent(new
                {
                    candidates = new[]
                    {
                        new { itemIds = new[] { "a1", "q1", "g1" }, explanation = "Trùng bộ hiện tại.", styleBadges = Array.Empty<string>() },
                        new { itemIds = new[] { "a2", "q1", "g1" }, explanation = "Trùng áo ngày liền trước.", styleBadges = new[] { "Tông sáng" } },
                        new { itemIds = new[] { "a3", "q3", "g1" }, explanation = "Bộ mới hoàn toàn không trùng ngày liền kề.", styleBadges = new[] { "Tông trung tính", "Hợp trời mưa" } }
                    }
                });
            };

            using var client = app.CreateClient();
            using var response = await client.PostAsJsonAsync("/api/weekly-outfits/swap-day", SwapRequest());
            Expect(response.StatusCode == HttpStatusCode.OK, $"Swap-day failed: {await response.Content.ReadAsStringAsync()}");
            var body = await response.Content.ReadFromJsonAsync<JsonElement>();
            var day = body.GetProperty("day");
            Expect(body.GetProperty("status").GetString() == "ok" && !day.GetProperty("hasAdjacentRepeat").GetBoolean(), "Expected clean non-repeating swap");
            Expect(day.GetProperty("itemIds").EnumerateArray().Select(x => x.GetString()).SequenceEqual(["a3", "q3", "g1"]), "Did not pick non-repeating candidate");
            Expect(day.GetProperty("weather").GetProperty("conditionCode").GetString() == "rain", "Missing target day weather");
        }));

        tests.Add(("m2b swap-day falls back with hasAdjacentRepeat when all new candidates repeat adjacent days and handles no_new_outfits", async () =>
        {
            using var app = new ApiFactory();
            app.Reply = (_, _) => Task.FromResult(Samples.GroqContent(new
            {
                candidates = new[]
                {
                    new { itemIds = new[] { "a2", "q1", "g1" }, explanation = "Bộ mới nhưng dùng lại áo ngày trước.", styleBadges = new[] { "Tông sáng" } }
                }
            }));

            var req = SwapRequest();
            req["location"] = null;
            using var client = app.CreateClient();
            using var res1 = await client.PostAsJsonAsync("/api/weekly-outfits/swap-day", req);
            var body1 = await res1.Content.ReadFromJsonAsync<JsonElement>();
            Expect(res1.StatusCode == HttpStatusCode.OK &&
                body1.GetProperty("day").GetProperty("hasAdjacentRepeat").GetBoolean() &&
                body1.GetProperty("notice").GetString()!.Contains("món chính"), "Fallback repeat flag/notice missing");

            // Exhausted case returns no_new_outfits cleanly.
            app.Reply = (_, _) => Task.FromResult(Samples.GroqContent(new { candidates = Array.Empty<object>() }));
            using var res2 = await client.PostAsJsonAsync("/api/weekly-outfits/swap-day", req);
            var body2 = await res2.Content.ReadFromJsonAsync<JsonElement>();
            Expect(res2.StatusCode == HttpStatusCode.OK &&
                body2.GetProperty("status").GetString() == "no_new_outfits" &&
                body2.GetProperty("day").ValueKind == JsonValueKind.Null, "Expected no_new_outfits");
        }));

        foreach (var invalid in new[] { "too-few-days", "too-many-days", "unsorted-dates", "wide-span", "bad-latitude", "bad-preset" })
        {
            tests.Add(($"m2b weekly rejects invalid input before providers: {invalid}", async () =>
            {
                using var app = new ApiFactory();
                app.Reply = (_, _) => throw new Exception("Invalid weekly request reached provider");
                var req = WeeklyRequest(withLocation: true);
                switch (invalid)
                {
                    case "too-few-days": ((JsonArray)req["days"]!).RemoveAt(2); break;
                    case "too-many-days":
                        for (var d = 26; d <= 30; d++)
                            ((JsonArray)req["days"]!).Add(JsonSerializer.SerializeToNode(new { date = $"2026-11-{d}", occasion = "casual" }));
                        break;
                    case "unsorted-dates": req["days"]![1]!["date"] = "2026-11-23"; break;
                    case "wide-span": req["days"]![2]!["date"] = "2026-12-20"; break;
                    case "bad-latitude": req["location"]!["latitude"] = 95.0; break;
                    case "bad-preset": req["stylePreset"] = "punk"; break;
                }
                using var client = app.CreateClient();
                using var response = await client.PostAsJsonAsync("/api/weekly-outfits", req);
                Expect(response.StatusCode == HttpStatusCode.BadRequest, $"Expected 400 for {invalid}, got {response.StatusCode}");
            }));
        }

        tests.Add(("m2b weekly and swap-day enforce auth, incomplete wardrobe 422, and safe Groq 502/429 errors", async () =>
        {
            // Auth required when enabled
            using (var authApp = new ApiFactory { RequireAuth = true })
            {
                authApp.Reply = (_, _) => throw new Exception("Unauthenticated request reached provider");
                using var authClient = authApp.CreateClient();
                using var r1 = await authClient.PostAsJsonAsync("/api/weekly-outfits", WeeklyRequest(withLocation: false));
                using var r2 = await authClient.PostAsJsonAsync("/api/weekly-outfits/swap-day", SwapRequest());
                Expect(r1.StatusCode == HttpStatusCode.Unauthorized && r2.StatusCode == HttpStatusCode.Unauthorized, "Weekly endpoints bypassed auth");
            }

            // Incomplete wardrobe 422 before calling providers
            using (var app = new ApiFactory())
            {
                app.Reply = (_, _) => throw new Exception("Incomplete wardrobe reached provider");
                var req = WeeklyRequest(withLocation: true);
                req["items"] = JsonSerializer.SerializeToNode(new[] { new { itemId = "a1", name = "Chỉ có áo", category = "top" } });
                using var client = app.CreateClient();
                using var r = await client.PostAsJsonAsync("/api/weekly-outfits", req);
                Expect(r.StatusCode == HttpStatusCode.UnprocessableEntity, $"Expected 422, got {r.StatusCode}");
            }

            // Missing day from Groq -> 502
            using (var app = new ApiFactory())
            {
                app.Reply = (_, _) => Task.FromResult(Samples.GroqContent(new
                {
                    days = new[]
                    {
                        new { date = "2026-11-23", itemIds = new[] { "a1", "q1" }, explanation = "Thiếu 2 ngày.", styleBadges = Array.Empty<string>() }
                    }
                }));
                using var client = app.CreateClient();
                using var r = await client.PostAsJsonAsync("/api/weekly-outfits", WeeklyRequest(withLocation: false));
                Expect(r.StatusCode == HttpStatusCode.BadGateway, $"Expected 502 for incomplete weekly result, got {r.StatusCode}");
            }
        }));

        tests.Add(("m2b & outfit suggestion prompts enforce Vietnamese-only enum translation", async () =>
        {
            var prompts = new List<string>();
            using var app = new ApiFactory();
            app.Reply = async (request, _) =>
            {
                if (request.RequestUri!.Host == "api.open-meteo.com")
                    return OpenMeteoResult();
                if (request.RequestUri.Host != "api.groq.com")
                    throw new Exception($"Unexpected host: {request.RequestUri.Host}");
                using var body = JsonDocument.Parse(await request.Content!.ReadAsStringAsync());
                var sys = body.RootElement.GetProperty("messages")[0].GetProperty("content").GetString() ?? "";
                prompts.Add(sys);
                if (sys.Contains("weekly_swap_day") || sys.Contains("replacing ONE day's outfit"))
                {
                    return Samples.GroqContent(new
                    {
                        candidates = new[]
                        {
                            new { itemIds = new[] { "a2", "q2" }, explanation = "Bộ phom suông gọn gàng.", styleBadges = new[] { "Tông trung tính" } }
                        }
                    });
                }
                if (sys.Contains("weekly wardrobe stylist"))
                {
                    return Samples.GroqContent(new
                    {
                        days = new[]
                        {
                            new { date = "2026-11-23", itemIds = new[] { "a1", "q1" }, explanation = "Bộ 1.", styleBadges = new[] { "Tối giản" } },
                            new { date = "2026-11-24", itemIds = new[] { "a2", "q2" }, explanation = "Bộ 2.", styleBadges = new[] { "Tối giản" } },
                            new { date = "2026-11-25", itemIds = new[] { "a3", "q3" }, explanation = "Bộ 3.", styleBadges = new[] { "Tối giản" } }
                        }
                    });
                }
                return Samples.GroqContent(new
                {
                    outfits = new[]
                    {
                        new { itemIds = new[] { "a1", "q1" }, explanation = "Bộ phom suông thường ngày.", styleBadges = new[] { "Tối giản" } }
                    }
                });
            };

            using var client = app.CreateClient();
            using var rSuggest = await client.PostAsJsonAsync("/api/outfit-suggestions", Samples.Outfit());
            using var rWeekly = await client.PostAsJsonAsync("/api/weekly-outfits", WeeklyRequest(withLocation: false));
            using var rSwap = await client.PostAsJsonAsync("/api/weekly-outfits/swap-day", SwapRequest());

            Expect(rSuggest.StatusCode == HttpStatusCode.OK && rWeekly.StatusCode == HttpStatusCode.OK && rSwap.StatusCode == HttpStatusCode.OK,
                $"Prompt check endpoints did not return 200: suggest={rSuggest.StatusCode}, weekly={rWeekly.StatusCode}, swap={rSwap.StatusCode}");
            Expect(prompts.Count == 3, $"Expected 3 Groq calls, got {prompts.Count}");
            foreach (var p in prompts)
            {
                Expect(p.Contains("phom suông") && p.Contains("kẻ caro") && p.Contains("thường ngày"),
                    "Groq system prompt missing Vietnamese enum translation instructions");
            }
        }));

        tests.Add(("m2b weekly repairs invalid top+dress day in one targeted follow-up and clamps excess styleBadges", async () =>
        {
            using var app = new ApiFactory();
            var groqCalls = 0;
            app.Reply = async (message, ct) =>
            {
                groqCalls++;
                var payload = await message.Content!.ReadFromJsonAsync<JsonElement>(ct);
                using var input = JsonDocument.Parse(payload.GetProperty("messages")[1].GetProperty("content").GetString()!);
                if (groqCalls == 1)
                {
                    return Samples.GroqContent(new
                    {
                        days = new[]
                        {
                            new
                            {
                                date = "2026-11-23",
                                itemIds = new[] { "a1", "q1", "g1" },
                                explanation = "Áo trắng phối quần đen và giày trắng gọn gàng.",
                                styleBadges = new[] { "Tông trung tính", "Tối giản", "Công sở", "Thẻ dư thứ tư" }
                            },
                            new
                            {
                                date = "2026-11-24",
                                itemIds = new[] { "a2", "q2", "g1" },
                                explanation = "Áo xanh phối quần be nhẹ nhàng.",
                                styleBadges = new[] { "Tông sáng" }
                            },
                            new
                            {
                                date = "2026-11-25",
                                itemIds = new[] { "a1", "v1", "g1" },
                                explanation = "Áo trắng ghép váy liền sai quy tắc.",
                                styleBadges = new[] { "Lỗi ghép" }
                            }
                        }
                    });
                }

                var repairDays = input.RootElement.GetProperty("days");
                Expect(repairDays.GetArrayLength() == 1 && repairDays[0].GetProperty("date").GetString() == "2026-11-25",
                    "Repair call should request only the single invalid date 2026-11-25");
                return Samples.GroqContent(new
                {
                    days = new[]
                    {
                        new
                        {
                            date = "2026-11-25",
                            itemIds = new[] { "v1", "g1" },
                            explanation = "Váy liền xanh rêu phối giày trắng gọn gàng.",
                            styleBadges = new[] { "Tối giản" }
                        }
                    }
                });
            };

            var req = WeeklyRequest(withLocation: false);
            var items = (JsonArray)req["items"]!;
            items.Add(JsonSerializer.SerializeToNode(new { itemId = "v1", name = "Váy liền xanh rêu", category = "dress", colors = new[] { "green" } }));

            using var client = app.CreateClient();
            using var response = await client.PostAsJsonAsync("/api/weekly-outfits", req);
            var text = await response.Content.ReadAsStringAsync();
            Expect(response.StatusCode == HttpStatusCode.OK, $"Expected 200 after repair, got {response.StatusCode}: {text}");
            using var body = JsonDocument.Parse(text);
            var outDays = body.RootElement.GetProperty("days");
            Expect(outDays.GetArrayLength() == 3, "Expected 3 repaired days");
            Expect(outDays[0].GetProperty("styleBadges").GetArrayLength() == 3, "Excess styleBadges were not clamped to 3");
            Expect(outDays[2].GetProperty("itemIds").EnumerateArray().Select(x => x.GetString()).SequenceEqual(["v1", "g1"]),
                "Day 3 was not repaired to valid dress+shoes");
            Expect(groqCalls == 3, $"Expected 3 Groq calls (initial + 1 repair + Round 2 critique), got {groqCalls}");
        }));

        tests.Add(("m2b weekly falls back to MET Norway when Open-Meteo returns 429", async () =>
        {
            using var app = new ApiFactory();
            var openMeteoCalls = 0;
            var metNoCalls = 0;
            app.Reply = (request, _) =>
            {
                var host = request.RequestUri!.Host;
                if (host == "api.open-meteo.com")
                {
                    openMeteoCalls++;
                    return Task.FromResult(new HttpResponseMessage(HttpStatusCode.TooManyRequests)
                    {
                        Content = new StringContent("OPEN_METEO_RATE_LIMIT")
                    });
                }
                if (host == "api.met.no")
                {
                    metNoCalls++;
                    Expect(request.Headers.UserAgent.Count > 0, "Missing User-Agent header for MET Norway");
                    return Task.FromResult(MetNoResult());
                }
                return Task.FromResult(Samples.GroqContent(new
                {
                    days = new[]
                    {
                        new { date = "2026-11-23", itemIds = new[] { "a1", "q1", "g1" }, explanation = "Bộ 1.", styleBadges = Array.Empty<string>() },
                        new { date = "2026-11-24", itemIds = new[] { "a2", "q2", "g1" }, explanation = "Bộ 2.", styleBadges = Array.Empty<string>() },
                        new { date = "2026-11-25", itemIds = new[] { "a3", "q3", "g1" }, explanation = "Bộ 3.", styleBadges = Array.Empty<string>() }
                    }
                }));
            };

            using var client = app.CreateClient();
            using var response = await client.PostAsJsonAsync("/api/weekly-outfits", WeeklyRequest(withLocation: true));
            var text = await response.Content.ReadAsStringAsync();
            Expect(response.StatusCode == HttpStatusCode.OK, $"MET Norway fallback failed: {response.StatusCode} {text}");
            using var body = JsonDocument.Parse(text);
            Expect(body.RootElement.GetProperty("notice").ValueKind == JsonValueKind.Null, "Unexpected notice when MET Norway succeeded");
            var days = body.RootElement.GetProperty("days");
            Expect(days[0].GetProperty("weather").GetProperty("conditionCode").GetString() == "clear", "Expected clear on day 1 from MET Norway");
            Expect(days[1].GetProperty("weather").GetProperty("conditionCode").GetString() == "rain", "Expected rain on day 2 from MET Norway");
            Expect(days[2].GetProperty("weather").GetProperty("conditionCode").GetString() == "cloudy", "Expected cloudy on day 3 from MET Norway");
            Expect(openMeteoCalls == 1 && metNoCalls == 1, $"Expected 1 Open-Meteo + 1 MET Norway call, got {openMeteoCalls}/{metNoCalls}");
        }));

        tests.Add(("m2b weekly filters women items out of prompt, schema enum, and styleMemory when note requests men", async () =>
        {
            string? capturedPayload = null;
            using var app = new ApiFactory
            {
                Reply = (req, _) =>
                {
                    capturedPayload = req.Content!.ReadAsStringAsync().GetAwaiter().GetResult();
                    return Task.FromResult(Samples.GroqContent(new
                    {
                        days = new[]
                        {
                            new { date = "2026-11-23", itemIds = new[] { "sample_m_top_oxford_white", "sample_pants_black_trousers", "sample_shoes_white_sneakers" }, explanation = "Áo sơ mi Oxford trắng phối quần tây ống suông đen và giày sneaker trắng gọn gàng.", styleBadges = new[] { "Tông trung tính" } },
                            new { date = "2026-11-24", itemIds = new[] { "sample_m_top_oxford_blue", "sample_pants_beige_chinos", "sample_shoes_white_sneakers" }, explanation = "Áo sơ mi Oxford xanh nhạt phối quần kaki màu be sáng và giày sneaker trắng.", styleBadges = new[] { "Lịch sự" } },
                            new { date = "2026-11-25", itemIds = new[] { "sample_top_navy_polo", "sample_pants_black_trousers", "sample_shoes_white_sneakers" }, explanation = "Áo polo xanh navy phối quần tây đen và giày sneaker trắng.", styleBadges = new[] { "Gọn gàng" } }
                        }
                    }));
                }
            };

            using var client = app.CreateClient();
            var reqBody = MixedGenderWeeklyRequest(noteAll: "đồ cho nam");
            using var response = await client.PostAsJsonAsync("/api/weekly-outfits", reqBody);
            Expect(response.StatusCode == HttpStatusCode.OK, $"Expected 200, got {response.StatusCode}: {await response.Content.ReadAsStringAsync()}");
            Expect(capturedPayload is not null, "Expected Groq payload");
            Expect(!capturedPayload!.Contains("sample_skirt_brown_midi", StringComparison.Ordinal), "Skirt leaked into men-only prompt/schema");
            Expect(!capturedPayload.Contains("sample_dress_olive_midi", StringComparison.Ordinal), "Dress leaked into men-only prompt/schema");
            Expect(!capturedPayload.Contains("sample_w_top_pastel_blouse", StringComparison.Ordinal), "Women blouse leaked into men-only prompt/schema");

            // Geographic "miền Nam" must NOT trigger men-only filtering
            string? geoPayload = null;
            using var geoApp = new ApiFactory
            {
                Reply = (req, _) =>
                {
                    geoPayload = req.Content!.ReadAsStringAsync().GetAwaiter().GetResult();
                    return Task.FromResult(Samples.GroqContent(new
                    {
                        days = new[]
                        {
                            new { date = "2026-11-23", itemIds = new[] { "sample_dress_olive_midi", "sample_shoes_white_sneakers" }, explanation = "Váy midi xanh rêu phối giày sneaker trắng.", styleBadges = Array.Empty<string>() },
                            new { date = "2026-11-24", itemIds = new[] { "sample_m_top_oxford_white", "sample_pants_black_trousers", "sample_shoes_white_sneakers" }, explanation = "Áo sơ mi Oxford trắng phối quần tây đen và giày sneaker trắng.", styleBadges = Array.Empty<string>() },
                            new { date = "2026-11-25", itemIds = new[] { "sample_w_top_pastel_blouse", "sample_skirt_brown_midi", "sample_shoes_white_sneakers" }, explanation = "Áo blouse hồng phấn phối chân váy nâu và giày sneaker trắng.", styleBadges = Array.Empty<string>() }
                        }
                    }));
                }
            };
            using var geoClient = geoApp.CreateClient();
            using var geoResp = await geoClient.PostAsJsonAsync("/api/weekly-outfits", MixedGenderWeeklyRequest(noteAll: "công tác miền Nam"));
            Expect(geoResp.StatusCode == HttpStatusCode.OK, "Geographic note failed");
            Expect(geoPayload!.Contains("sample_skirt_brown_midi", StringComparison.Ordinal), "Geographic 'miền Nam' falsely filtered women items");
        }));

        tests.Add(("m2b weekly rejects women items on men-noted day in mixed-note week and repairs with men-only allowlist", async () =>
        {
            var groqCalls = 0;
            string? repairPayload = null;
            using var app = new ApiFactory
            {
                Reply = (req, _) =>
                {
                    groqCalls++;
                    var raw = req.Content!.ReadAsStringAsync().GetAwaiter().GetResult();
                    if (groqCalls == 1)
                    {
                        return Task.FromResult(Samples.GroqContent(new
                        {
                            days = new[]
                            {
                                new { date = "2026-11-23", itemIds = new[] { "sample_dress_olive_midi", "sample_shoes_white_sneakers" }, explanation = "Váy midi xanh rêu.", styleBadges = Array.Empty<string>() },
                                new { date = "2026-11-24", itemIds = new[] { "sample_w_top_pastel_blouse", "sample_skirt_brown_midi", "sample_shoes_white_sneakers" }, explanation = "Áo blouse hồng phấn phối chân váy nâu và giày sneaker trắng.", styleBadges = Array.Empty<string>() },
                                new { date = "2026-11-25", itemIds = new[] { "sample_w_top_pastel_blouse", "sample_pants_beige_chinos", "sample_shoes_white_sneakers" }, explanation = "Áo blouse hồng phấn phối quần kaki be.", styleBadges = Array.Empty<string>() }
                            }
                        }));
                    }

                    if (groqCalls == 2) repairPayload = raw;
                    return Task.FromResult(Samples.GroqContent(new
                    {
                        days = new[]
                        {
                            new { date = "2026-11-23", itemIds = new[] { "sample_m_top_oxford_white", "sample_pants_black_trousers", "sample_shoes_white_sneakers" }, explanation = "Áo sơ mi Oxford trắng phối quần tây đen và giày sneaker trắng.", styleBadges = Array.Empty<string>() },
                            new { date = "2026-11-25", itemIds = new[] { "sample_top_navy_polo", "sample_pants_beige_chinos", "sample_shoes_white_sneakers" }, explanation = "Áo polo xanh navy phối quần kaki be và giày sneaker trắng.", styleBadges = Array.Empty<string>() }
                        }
                    }));
                }
            };

            using var client = app.CreateClient();
            var reqBody = MixedGenderWeeklyRequest(noteDay1: "đồ cho nam", noteDay2: null, noteDay3: "đồ cho nam");
            using var response = await client.PostAsJsonAsync("/api/weekly-outfits", reqBody);
            Expect(response.StatusCode == HttpStatusCode.OK, $"Expected 200 after repair, got {response.StatusCode}");
            Expect(groqCalls == 4, $"Expected 4 Groq calls (initial + repair + Round 2 critique fallback), got {groqCalls}");
            Expect(repairPayload is not null && !repairPayload.Contains("sample_dress_olive_midi", StringComparison.Ordinal), "Repair enum still included women items");
            Expect(repairPayload!.Contains("genderConstraint", StringComparison.Ordinal), "Repair prompt missing genderConstraint");

            using var body = JsonDocument.Parse(await response.Content.ReadAsStringAsync());
            var days = body.RootElement.GetProperty("days");
            var day1Ids = days[0].GetProperty("itemIds").EnumerateArray().Select(x => x.GetString()).ToArray();
            var day3Ids = days[2].GetProperty("itemIds").EnumerateArray().Select(x => x.GetString()).ToArray();
            Expect(!day1Ids.Contains("sample_dress_olive_midi") && !day3Ids.Contains("sample_w_top_pastel_blouse"), "Women item remained on men-noted day");
        }));

        tests.Add(("m2b weekly and swap-day enforce men-only filtering and return 422 when no eligible men outfit exists", async () =>
        {
            string? swapPayload = null;
            using var app = new ApiFactory
            {
                Reply = (req, _) =>
                {
                    swapPayload = req.Content!.ReadAsStringAsync().GetAwaiter().GetResult();
                    return Task.FromResult(Samples.GroqContent(new
                    {
                        candidates = new[]
                        {
                            new { itemIds = new[] { "sample_m_top_oxford_white", "sample_skirt_brown_midi", "sample_shoes_white_sneakers" }, explanation = "Áo sơ mi phối chân váy.", styleBadges = Array.Empty<string>() },
                            new { itemIds = new[] { "sample_m_top_oxford_blue", "sample_pants_beige_chinos", "sample_shoes_white_sneakers" }, explanation = "Áo sơ mi Oxford xanh nhạt phối quần kaki màu be sáng và giày sneaker trắng.", styleBadges = Array.Empty<string>() }
                        }
                    }));
                }
            };

            using var client = app.CreateClient();
            var swapBody = JsonSerializer.SerializeToNode(new
            {
                targetDay = new { date = "2026-11-24", occasion = "work", note = "đồ cho nam" },
                stylePreset = "smart_casual",
                currentItemIds = new[] { "sample_m_top_oxford_white", "sample_pants_black_trousers", "sample_shoes_white_sneakers" },
                excludedOutfits = Array.Empty<string[]>(),
                previousDayItemIds = Array.Empty<string>(),
                nextDayItemIds = Array.Empty<string>(),
                items = MixedGenderWardrobe()
            })!;
            using var swapResp = await client.PostAsJsonAsync("/api/weekly-outfits/swap-day", swapBody);
            Expect(swapResp.StatusCode == HttpStatusCode.OK, $"Swap-day failed: {swapResp.StatusCode}");
            Expect(swapPayload is not null && !swapPayload.Contains("sample_skirt_brown_midi", StringComparison.Ordinal), "Skirt leaked into swap-day prompt/enum");

            // Dress+skirt-only closet with "đồ cho nam" must return 422 without calling Groq
            var calls = 0;
            using var emptyApp = new ApiFactory { Reply = (_, _) => { calls++; return Task.FromResult(Samples.GroqContent(new { })); } };
            using var emptyClient = emptyApp.CreateClient();
            var womenOnlyItems = new object[]
            {
                new { itemId = "w1", name = "Áo blouse nữ", category = "top", colors = new[] { "pink" } },
                new { itemId = "w2", name = "Chân váy nâu", category = "skirt", colors = new[] { "brown" } },
                new { itemId = "w3", name = "Đầm olive", category = "dress", colors = new[] { "green" } },
                new { itemId = "w4", name = "Giày cao gót", category = "shoes", colors = new[] { "black" } }
            };
            var badWeekly = JsonSerializer.SerializeToNode(new
            {
                days = new[]
                {
                    new { date = "2026-11-23", occasion = "work", note = (string?)"đồ cho nam" },
                    new { date = "2026-11-24", occasion = "work", note = (string?)null },
                    new { date = "2026-11-25", occasion = "casual", note = (string?)null }
                },
                stylePreset = "auto",
                items = womenOnlyItems
            })!;
            using var badWeeklyResp = await emptyClient.PostAsJsonAsync("/api/weekly-outfits", badWeekly);
            Expect(badWeeklyResp.StatusCode == HttpStatusCode.UnprocessableEntity, $"Expected 422 for weekly, got {badWeeklyResp.StatusCode}");
            Expect(calls == 0, "Weekly 422 should not call Groq");
        }));

        tests.Add(("m2b weekly and swap-day replace hallucinated explanations and badges while preserving grounded AI explanations", async () =>
        {
            using var app = new ApiFactory
            {
                Reply = (_, _) => Task.FromResult(Samples.GroqContent(new
                {
                    days = new[]
                    {
                        // Day 1: wrong colors & subtypes -> should be rewritten deterministically
                        new { date = "2026-11-23", itemIds = new[] { "sample_m_top_oxford_blue", "sample_pants_beige_chinos", "sample_m_shoes_brown_loafers" }, explanation = "Áo thun trắng phối quần tây đen và giày sneaker trắng gọn gàng.", styleBadges = new[] { "Tông trung tính" } },
                        // Day 2: swapped slot colors (uses black_trousers so no adjacent pants repeat triggers day swap) -> should be rewritten deterministically
                        new { date = "2026-11-24", itemIds = new[] { "sample_m_top_black_tee", "sample_pants_black_trousers", "sample_shoes_white_sneakers" }, explanation = "Áo thun trắng phối quần tây be và giày trắng năng động.", styleBadges = Array.Empty<string>() },
                        // Day 3: hallucinated blazer + rain when weather == null
                        new { date = "2026-11-25", itemIds = new[] { "sample_top_cream_shirt", "sample_pants_beige_chinos", "sample_shoes_white_sneakers" }, explanation = "Áo sơ mi be phối quần kaki be khoác thêm áo blazer xám cho ngày mưa.", styleBadges = new[] { "Hợp trời mưa", "Có lớp khoác", "Tông trung tính" } }
                    }
                }))
            };

            using var client = app.CreateClient();
            var reqBody = MixedGenderWeeklyRequest(noteAll: null);
            using var response = await client.PostAsJsonAsync("/api/weekly-outfits", reqBody);
            Expect(response.StatusCode == HttpStatusCode.OK, $"Expected 200, got {response.StatusCode}");
            using var body = JsonDocument.Parse(await response.Content.ReadAsStringAsync());
            var days = body.RootElement.GetProperty("days");

            var exp1 = days[0].GetProperty("explanation").GetString()!;
            Expect(exp1.Contains("Áo sơ mi Oxford xanh nhạt", StringComparison.Ordinal) && !exp1.Contains("Áo thun trắng", StringComparison.Ordinal), $"Day 1 explanation not grounded: {exp1}");

            var exp2 = days[1].GetProperty("explanation").GetString()!;
            Expect(exp2.Contains("Áo thun đen phom rộng nam", StringComparison.Ordinal) && exp2.Contains("Quần tây ống suông đen", StringComparison.Ordinal), $"Day 2 explanation not grounded: {exp2}");

            var exp3 = days[2].GetProperty("explanation").GetString()!;
            Expect(!exp3.Contains("blazer", StringComparison.OrdinalIgnoreCase) && !exp3.Contains("mưa", StringComparison.OrdinalIgnoreCase), $"Day 3 explanation retained hallucination: {exp3}");
            var badges3 = days[2].GetProperty("styleBadges").EnumerateArray().Select(b => b.GetString()).ToArray();
            Expect(badges3.SequenceEqual(["Tông trung tính"]), $"Expected only ['Tông trung tính'], got [{string.Join(", ", badges3)}]");

            // Grounded AI explanation with bare "xanh" and negated outerwear mention must be preserved verbatim
            const string accurateText = "Áo sơ mi Oxford xanh nhạt phối quần tây đen và giày sneaker trắng, không cần áo khoác cho buổi họp.";
            using var okApp = new ApiFactory
            {
                Reply = (_, _) => Task.FromResult(Samples.GroqContent(new
                {
                    candidates = new[]
                    {
                        new { itemIds = new[] { "sample_m_top_oxford_blue", "sample_pants_black_trousers", "sample_shoes_white_sneakers" }, explanation = accurateText, styleBadges = new[] { "Tông trung tính" } }
                    }
                }))
            };
            using var okClient = okApp.CreateClient();
            var swapReq = JsonSerializer.SerializeToNode(new
            {
                targetDay = new { date = "2026-11-24", occasion = "work", note = (string?)null },
                stylePreset = "auto",
                currentItemIds = new[] { "sample_top_navy_polo", "sample_pants_beige_chinos", "sample_shoes_white_sneakers" },
                excludedOutfits = Array.Empty<string[]>(),
                previousDayItemIds = Array.Empty<string>(),
                nextDayItemIds = Array.Empty<string>(),
                items = MixedGenderWardrobe()
            })!;
            using var swapOk = await okClient.PostAsJsonAsync("/api/weekly-outfits/swap-day", swapReq);
            Expect(swapOk.StatusCode == HttpStatusCode.OK, "Grounded swap-day failed");
            using var swapDoc = JsonDocument.Parse(await swapOk.Content.ReadAsStringAsync());
            Expect(swapDoc.RootElement.GetProperty("day").GetProperty("explanation").GetString() == accurateText, "Grounded AI explanation was unnecessarily overwritten");
        }));

        tests.Add(("m2b weekly does not swap adjacent days when explanation hardcodes a specific weekday", async () =>
        {
            using var app = new ApiFactory
            {
                Reply = (_, _) => Task.FromResult(Samples.GroqContent(new
                {
                    days = new[]
                    {
                        new { date = "2026-11-23", itemIds = new[] { "a1", "q1", "g1" }, explanation = "Áo trắng phối quần đen cho thứ Hai.", styleBadges = Array.Empty<string>() },
                        new { date = "2026-11-24", itemIds = new[] { "a1", "q2", "g1" }, explanation = "Áo trắng phối quần be cho thứ Ba.", styleBadges = Array.Empty<string>() },
                        new { date = "2026-11-25", itemIds = new[] { "a2", "q3", "g1" }, explanation = "Áo xanh phối quần xám cho thứ Tư.", styleBadges = Array.Empty<string>() }
                    }
                }))
            };

            using var client = app.CreateClient();
            var reqBody = JsonSerializer.SerializeToNode(new
            {
                days = new[]
                {
                    new { date = "2026-11-23", occasion = "work", note = (string?)null },
                    new { date = "2026-11-24", occasion = "work", note = (string?)null },
                    new { date = "2026-11-25", occasion = "work", note = (string?)null }
                },
                stylePreset = "auto",
                items = Wardrobe()
            })!;
            using var response = await client.PostAsJsonAsync("/api/weekly-outfits", reqBody);
            Expect(response.StatusCode == HttpStatusCode.OK, $"Expected 200, got {response.StatusCode}");
            using var body = JsonDocument.Parse(await response.Content.ReadAsStringAsync());
            var days = body.RootElement.GetProperty("days");
            Expect(days[0].GetProperty("explanation").GetString()!.Contains("thứ Hai", StringComparison.Ordinal), "Day 1 weekday was swapped");
            Expect(days[2].GetProperty("explanation").GetString()!.Contains("thứ Tư", StringComparison.Ordinal), "Day 3 weekday was swapped");
        }));

        tests.Add(("m2b weekly Round 2 critique improves plan and fails safe to Round 1 on critique 502", async () =>
        {
            using var app1 = new ApiFactory
            {
                CritiqueProviderOrder = ["groq", "gemini"]
            };
            var round = 0;
            app1.Reply = (_, _) =>
            {
                round++;
                if (round == 1)
                {
                    return Task.FromResult(Samples.GroqContent(new
                    {
                        days = new[]
                        {
                            new { date = "2026-11-23", itemIds = new[] { "a1", "q1", "g1" }, explanation = "Áo trắng phối quần đen và giày trắng.", styleBadges = new[] { "Tông trung tính" } },
                            new { date = "2026-11-24", itemIds = new[] { "a2", "q2", "g1" }, explanation = "Áo xanh phối quần be và giày trắng.", styleBadges = new[] { "Tối giản" } },
                            new { date = "2026-11-25", itemIds = new[] { "a3", "q3", "g1" }, explanation = "Áo xám phối quần đen và giày trắng.", styleBadges = new[] { "Tông trung tính" } }
                        }
                    }));
                }
                return Task.FromResult(Samples.GroqContent(new
                {
                    critiqueSummary = "Nâng cấp ngày 1 dùng quần q2 cân bằng hơn.",
                    days = new[]
                    {
                        new { date = "2026-11-23", itemIds = new[] { "a1", "q2", "g1" }, explanation = "Áo trắng phối quần be và giày trắng tinh tế.", styleBadges = new[] { "Cân bằng phom" } },
                        new { date = "2026-11-24", itemIds = new[] { "a2", "q1", "g1" }, explanation = "Áo xanh phối quần đen và giày trắng gọn gàng.", styleBadges = new[] { "Tông trung tính" } },
                        new { date = "2026-11-25", itemIds = new[] { "a3", "q3", "g1" }, explanation = "Áo xám phối quần đen và giày trắng tối giản.", styleBadges = new[] { "Tối giản" } }
                    }
                }));
            };
            using var client1 = app1.CreateClient();
            using var res1 = await client1.PostAsJsonAsync("/api/weekly-outfits", WeeklyRequest(withLocation: false));
            Expect(res1.StatusCode == HttpStatusCode.OK, "Expected 200 when Round 2 succeeds");
            var body1 = await res1.Content.ReadFromJsonAsync<JsonElement>();
            Expect(body1.GetProperty("days")[0].GetProperty("itemIds")[1].GetString() == "q2", "Round 2 refinement was not adopted");

            // Fail-safe: Round 2 returns 502 -> still returns Round 1 valid draft!
            using var app2 = new ApiFactory { CritiqueProviderOrder = ["gemini"] };
            app2.Reply = (message, _) =>
            {
                if (message.RequestUri!.Host == "generativelanguage.googleapis.com")
                    return Task.FromResult(new HttpResponseMessage(HttpStatusCode.BadGateway));
                return Task.FromResult(Samples.GroqContent(new
                {
                    days = new[]
                    {
                        new { date = "2026-11-23", itemIds = new[] { "a1", "q1", "g1" }, explanation = "Áo trắng phối quần đen và giày trắng.", styleBadges = new[] { "Tông trung tính" } },
                        new { date = "2026-11-24", itemIds = new[] { "a2", "q2", "g1" }, explanation = "Áo xanh phối quần be và giày trắng.", styleBadges = new[] { "Tối giản" } },
                        new { date = "2026-11-25", itemIds = new[] { "a3", "q3", "g1" }, explanation = "Áo xám phối quần đen và giày trắng.", styleBadges = new[] { "Tối giản" } }
                    }
                }));
            };
            using var client2 = app2.CreateClient();
            using var res2 = await client2.PostAsJsonAsync("/api/weekly-outfits", WeeklyRequest(withLocation: false));
            Expect(res2.StatusCode == HttpStatusCode.OK, $"Expected 200 fail-safe when Round 2 fails, got {res2.StatusCode}");
            var body2 = await res2.Content.ReadFromJsonAsync<JsonElement>();
            Expect(body2.GetProperty("days")[0].GetProperty("itemIds")[1].GetString() == "q1", "Fail-safe did not preserve Round 1 draft");
        }));

        tests.Add(("m2b weekly parses deep weather (apparentTemp, wind, uv), honors genderPreference and day anchorItemIds", async () =>
        {
            using var app = new ApiFactory { EnableSecondPassReview = false };
            string? capturedUserContent = null;
            app.Reply = async (message, ct) =>
            {
                if (message.RequestUri!.Host == "api.open-meteo.com")
                {
                    return new HttpResponseMessage(HttpStatusCode.OK)
                    {
                        Content = JsonContent.Create(new
                        {
                            daily = new
                            {
                                time = new[] { "2026-11-23", "2026-11-24", "2026-11-25" },
                                weather_code = new[] { 0, 61, 3 },
                                temperature_2m_min = new[] { 24.0, 22.0, 23.0 },
                                temperature_2m_max = new[] { 33.0, 28.0, 30.0 },
                                precipitation_probability_max = new[] { 5, 70, 20 },
                                apparent_temperature_min = new[] { 25.0, 22.5, 23.5 },
                                apparent_temperature_max = new[] { 36.0, 29.0, 32.0 },
                                wind_speed_10m_max = new[] { 12.4, 28.6, 15.0 },
                                uv_index_max = new[] { 9.5, 4.0, 6.5 }
                            }
                        })
                    };
                }
                var payload = await message.Content!.ReadFromJsonAsync<JsonElement>(ct);
                capturedUserContent = payload.GetProperty("messages")[1].GetProperty("content").GetString();
                return Samples.GroqContent(new
                {
                    days = new[]
                    {
                        new { date = "2026-11-23", itemIds = new[] { "sample_m_top_oxford_white", "sample_pants_black_trousers", "sample_shoes_white_sneakers" }, explanation = "Áo sơ mi Oxford trắng phối quần tây đen và giày sneaker trắng.", styleBadges = new[] { "Tông trung tính" } },
                        new { date = "2026-11-24", itemIds = new[] { "sample_top_navy_polo", "sample_pants_beige_chinos", "sample_shoes_white_sneakers" }, explanation = "Áo polo xanh navy phối quần kaki be và giày sneaker trắng.", styleBadges = new[] { "Hợp trời mưa" } },
                        new { date = "2026-11-25", itemIds = new[] { "sample_m_top_oxford_white", "sample_pants_beige_chinos", "sample_shoes_white_sneakers" }, explanation = "Áo sơ mi Oxford trắng phối quần kaki be và giày sneaker trắng.", styleBadges = new[] { "Tối giản" } }
                    }
                });
            };

            var req = MixedGenderWeeklyRequest(noteDay1: null, noteDay2: null, noteDay3: null);
            req["styleMemory"] = JsonSerializer.SerializeToNode(new { genderPreference = "men" });
            req["days"]![0]!["occasion"] = "date";
            req["days"]![0]!["anchorItemIds"] = JsonSerializer.SerializeToNode(new[] { "sample_m_top_oxford_white" });
            req["location"] = JsonSerializer.SerializeToNode(new { latitude = 10.77, longitude = 106.70 });

            using var client = app.CreateClient();
            using var res = await client.PostAsJsonAsync("/api/weekly-outfits", req);
            Expect(res.StatusCode == HttpStatusCode.OK, $"Expected 200, got {res.StatusCode}: {await res.Content.ReadAsStringAsync()}");
            Expect(capturedUserContent is not null && !capturedUserContent.Contains("sample_dress_olive_midi"), "GenderPreference=men did not filter women items");
            var body = await res.Content.ReadFromJsonAsync<JsonElement>();
            var w0 = body.GetProperty("days")[0].GetProperty("weather");
            Expect(w0.GetProperty("uvIndexMax").GetDouble() == 9.5 && w0.GetProperty("windSpeedMaxKmh").GetDouble() == 12.4, "Deep weather fields missing from response");
        }));

        tests.Add(("m2b weekly women filter does not false-positive on Vietnamese 'màu men sứ'", async () =>
        {
            using var app = new ApiFactory { EnableSecondPassReview = false };
            string? capturedUser = null;
            app.Reply = async (message, ct) =>
            {
                var payload = await message.Content!.ReadFromJsonAsync<JsonElement>(ct);
                capturedUser = payload.GetProperty("messages")[1].GetProperty("content").GetString();
                return Samples.GroqContent(new
                {
                    days = new[]
                    {
                        new { date = "2026-11-23", itemIds = new[] { "w_men_su", "q_w", "g_w" }, explanation = "Áo sơ mi màu men sứ phối chân váy và giày trắng.", styleBadges = new[] { "Tối giản" } },
                        new { date = "2026-11-24", itemIds = new[] { "w_blouse", "q_w", "g_w" }, explanation = "Áo blouse phối chân váy và giày trắng.", styleBadges = new[] { "Tối giản" } },
                        new { date = "2026-11-25", itemIds = new[] { "w_men_su", "q_w", "g_w" }, explanation = "Áo sơ mi màu men sứ phối chân váy và giày trắng.", styleBadges = new[] { "Tối giản" } }
                    }
                });
            };

            var req = new
            {
                stylePreset = "minimalist",
                styleMemory = new { genderPreference = "women" },
                days = new[]
                {
                    new { date = "2026-11-23", occasion = "work" },
                    new { date = "2026-11-24", occasion = "casual" },
                    new { date = "2026-11-25", occasion = "work" }
                },
                items = new[]
                {
                    new { itemId = "w_men_su", name = "Áo sơ mi màu men sứ", category = "top", colors = new[] { "white" } },
                    new { itemId = "w_blouse", name = "Áo blouse nữ", category = "top", colors = new[] { "pink" } },
                    new { itemId = "q_w", name = "Chân váy midi", category = "skirt", colors = new[] { "black" } },
                    new { itemId = "g_w", name = "Giày trắng", category = "shoes", colors = new[] { "white" } }
                }
            };

            using var client = app.CreateClient();
            using var res = await client.PostAsJsonAsync("/api/weekly-outfits", req);
            Expect(res.StatusCode == HttpStatusCode.OK, $"Expected 200, got {res.StatusCode}");
            Expect(capturedUser is not null && capturedUser.Contains("w_men_su", StringComparison.Ordinal),
                "Item 'Áo sơ mi màu men sứ' was falsely filtered out by men regex");
        }));
    }

    private static object[] MixedGenderWardrobe() =>
    [
        new { itemId = "sample_m_top_oxford_white", name = "Áo sơ mi Oxford trắng nam", category = "top", subcategory = "Áo sơ mi", colors = new[] { "white" }, formality = "smart_casual", weatherWeight = "light" },
        new { itemId = "sample_m_top_oxford_blue", name = "Áo sơ mi Oxford xanh nhạt", category = "top", subcategory = "Áo sơ mi", colors = new[] { "blue" }, formality = "smart_casual", weatherWeight = "light" },
        new { itemId = "sample_m_top_black_tee", name = "Áo thun đen phom rộng nam", category = "top", subcategory = "Áo thun", colors = new[] { "black" }, formality = "casual", weatherWeight = "light" },
        new { itemId = "sample_top_navy_polo", name = "Áo polo xanh navy", category = "top", subcategory = "Áo polo", colors = new[] { "blue" }, formality = "smart_casual", weatherWeight = "light" },
        new { itemId = "sample_top_cream_shirt", name = "Áo sơ mi màu be phom rộng", category = "top", subcategory = "Áo sơ mi", colors = new[] { "beige" }, formality = "smart_casual", weatherWeight = "light" },
        new { itemId = "sample_pants_black_trousers", name = "Quần tây ống suông đen", category = "pants", subcategory = "Quần tây", colors = new[] { "black" }, formality = "smart_casual", weatherWeight = "medium" },
        new { itemId = "sample_pants_beige_chinos", name = "Quần kaki màu be sáng", category = "pants", subcategory = "Quần kaki", colors = new[] { "beige" }, formality = "smart_casual", weatherWeight = "light" },
        new { itemId = "sample_shoes_white_sneakers", name = "Giày sneaker trắng tối giản", category = "shoes", subcategory = "Sneaker", colors = new[] { "white" } },
        new { itemId = "sample_m_shoes_brown_loafers", name = "Giày lười da nâu cổ điển", category = "shoes", subcategory = "Giày lười", colors = new[] { "brown" } },
        new { itemId = "sample_skirt_brown_midi", name = "Chân váy midi nâu", category = "skirt", subcategory = "Chân váy", colors = new[] { "brown" }, formality = "smart_casual", weatherWeight = "light" },
        new { itemId = "sample_dress_olive_midi", name = "Váy midi xanh rêu", category = "dress", subcategory = "Váy liền", colors = new[] { "green" }, formality = "smart_casual", weatherWeight = "light" },
        new { itemId = "sample_w_top_pastel_blouse", name = "Áo blouse cổ nơ hồng phấn", category = "top", subcategory = "Áo blouse", colors = new[] { "pink" }, styleTags = new[] { "Hàn Quốc", "nữ tính" }, formality = "smart_casual", weatherWeight = "light" }
    ];

    private static JsonNode MixedGenderWeeklyRequest(
        string? noteAll = null,
        string? noteDay1 = null,
        string? noteDay2 = null,
        string? noteDay3 = null) => JsonSerializer.SerializeToNode(new
    {
        days = new[]
        {
            new { date = "2026-11-23", occasion = "work", note = noteDay1 ?? noteAll },
            new { date = "2026-11-24", occasion = "work", note = noteDay2 ?? noteAll },
            new { date = "2026-11-25", occasion = "work", note = noteDay3 ?? noteAll }
        },
        stylePreset = "smart_casual",
        styleMemory = new
        {
            likedOutfits = new[] { new[] { "sample_dress_olive_midi", "sample_shoes_white_sneakers" } }
        },
        items = MixedGenderWardrobe()
    })!;

    private static HttpResponseMessage MetNoResult() => new(HttpStatusCode.OK)
    {
        Content = JsonContent.Create(new
        {
            properties = new
            {
                timeseries = new object[]
                {
                    new
                    {
                        time = "2026-11-23T06:00:00Z",
                        data = new
                        {
                            instant = new { details = new { air_temperature = 31.2 } },
                            next_12_hours = new { summary = new { symbol_code = "clearsky_day" } }
                        }
                    },
                    new
                    {
                        time = "2026-11-24T06:00:00Z",
                        data = new
                        {
                            instant = new { details = new { air_temperature = 26.4 } },
                            next_12_hours = new { summary = new { symbol_code = "rain_day" } }
                        }
                    },
                    new
                    {
                        time = "2026-11-25T06:00:00Z",
                        data = new
                        {
                            instant = new { details = new { air_temperature = 28.0 } },
                            next_12_hours = new { summary = new { symbol_code = "cloudy" } }
                        }
                    }
                }
            }
        })
    };

    private static HttpResponseMessage OpenMeteoResult() => new(HttpStatusCode.OK)
    {
        Content = JsonContent.Create(new
        {
            daily = new
            {
                time = new[] { "2026-11-23", "2026-11-24", "2026-11-25" },
                weather_code = new[] { 0, 61, 3 },
                temperature_2m_min = new[] { 23.4, 22.1, 24.0 },
                temperature_2m_max = new[] { 31.8, 28.5, 30.2 },
                precipitation_probability_max = new[] { 10, 85, 25 }
            }
        })
    };

    private static JsonNode WeeklyRequest(bool withLocation) => JsonSerializer.SerializeToNode(new
    {
        days = new[]
        {
            new { date = "2026-11-23", occasion = "work", note = (string?)"Họp đầu tuần" },
            new { date = "2026-11-24", occasion = "study", note = (string?)null },
            new { date = "2026-11-25", occasion = "casual", note = (string?)null }
        },
        location = withLocation ? new { latitude = 10.771, longitude = 106.704 } : null,
        stylePreset = "smart_casual",
        items = Wardrobe()
    })!;

    private static JsonNode SwapRequest() => JsonSerializer.SerializeToNode(new
    {
        targetDay = new { date = "2026-11-24", occasion = "study", note = (string?)null },
        location = new { latitude = 10.771, longitude = 106.704 },
        stylePreset = "smart_casual",
        currentItemIds = new[] { "a1", "q1", "g1" },
        excludedOutfits = Array.Empty<string[]>(),
        previousDayItemIds = new[] { "a2", "q2", "g1" },
        nextDayItemIds = Array.Empty<string>(),
        items = Wardrobe()
    })!;

    private static object[] Wardrobe() =>
    [
        new { itemId = "a1", name = "Áo trắng", category = "top", colors = new[] { "white" }, formality = "smart_casual", weatherWeight = "light" },
        new { itemId = "a2", name = "Áo xanh", category = "top", colors = new[] { "blue" }, formality = "casual", weatherWeight = "light" },
        new { itemId = "a3", name = "Áo xám", category = "top", colors = new[] { "gray" }, formality = "smart_casual", weatherWeight = "medium" },
        new { itemId = "q1", name = "Quần đen", category = "pants", colors = new[] { "black" }, formality = "smart_casual", weatherWeight = "medium" },
        new { itemId = "q2", name = "Quần be", category = "pants", colors = new[] { "beige" }, formality = "casual", weatherWeight = "light" },
        new { itemId = "q3", name = "Quần xám", category = "pants", colors = new[] { "gray" }, formality = "smart_casual", weatherWeight = "medium" },
        new { itemId = "g1", name = "Giày trắng", category = "shoes", colors = new[] { "white" } },
        new { itemId = "c1", name = "Áo khoác mỏng", category = "outerwear", colors = new[] { "beige" }, weatherWeight = "light" }
    ];

    private static void Expect(bool condition, string message)
    {
        if (!condition) throw new Exception(message);
    }
}
