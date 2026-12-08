using System.Net;
using System.Net.Http.Headers;
using System.Net.Http.Json;
using System.Security.Cryptography;
using System.Text.Json;
using ClosetMind.Application.Services;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.IdentityModel.JsonWebTokens;
using Microsoft.IdentityModel.Tokens;

internal static class StylistAgentChecks
{
    internal static void Add(List<(string Name, Func<Task> Run)> tests)
    {
        tests.Add(("stylist agent exposes 6 Microsoft.Extensions.AI tools", () =>
        {
            using var app = new ApiFactory();
            using var scope = app.Services.CreateScope();
            var tools = scope.ServiceProvider.GetRequiredService<StylistAgentTools>();
            var names = tools.GetRegisteredTools().Select(t => t.Name).ToArray();
            Expect(names.Length == 6, $"Expected 6 AIFunction tools, got {names.Length}");
            foreach (var required in new[]
            {
                "search_destination_context",
                "get_weather_forecast",
                "filter_wardrobe_for_trip",
                "compose_travel_capsule",
                "plan_weekly_outfits",
                "suggest_quick_outfit"
            })
            {
                Expect(names.Contains(required, StringComparer.Ordinal), $"Missing tool: {required}");
            }
            return Task.CompletedTask;
        }));

        tests.Add(("travel-pack orchestrates geocoding, gemini grounding, weather, and capsule packing math", async () =>
        {
            using var app = new ApiFactory();
            var d1 = DateOnly.FromDateTime(DateTime.UtcNow.AddDays(1)).ToString("yyyy-MM-dd");
            var d2 = DateOnly.FromDateTime(DateTime.UtcNow.AddDays(2)).ToString("yyyy-MM-dd");
            var d3 = DateOnly.FromDateTime(DateTime.UtcNow.AddDays(3)).ToString("yyyy-MM-dd");

            app.Reply = (req, _) =>
            {
                var uri = req.RequestUri!;
                if (uri.Host.Contains("geocoding-api.open-meteo.com", StringComparison.OrdinalIgnoreCase))
                {
                    return Task.FromResult(JsonOk(new
                    {
                        results = new[]
                        {
                            new { name = "Đà Lạt", country = "Việt Nam", latitude = 11.94, longitude = 108.45 }
                        }
                    }));
                }

                if (uri.Host.Contains("api.open-meteo.com", StringComparison.OrdinalIgnoreCase))
                {
                    return Task.FromResult(JsonOk(new
                    {
                        daily = new
                        {
                            time = new[] { d1, d2, d3 },
                            weather_code = new[] { 3, 61, 2 },
                            temperature_2m_max = new[] { 22.0, 20.0, 23.0 },
                            temperature_2m_min = new[] { 14.0, 13.0, 15.0 },
                            precipitation_probability_max = new[] { 20, 70, 15 }
                        }
                    }));
                }

                if (uri.Host.Contains("generativelanguage.googleapis.com", StringComparison.OrdinalIgnoreCase))
                {
                    return Task.FromResult(JsonOk(new
                    {
                        candidates = new[]
                        {
                            new
                            {
                                finishReason = "STOP",
                                content = new
                                {
                                    parts = new[]
                                    {
                                        new
                                        {
                                            text = """
                                            ```json
                                            {
                                              "vibeSummary": "Đà Lạt se lạnh dịu nhẹ, hợp phối lớp với tông nâu be tại quán cà phê gỗ.",
                                              "dressEtiquette": "Nên mang thêm áo khoác mỏng cho buổi tối se lạnh.",
                                              "suggestedConcepts": ["Cà phê gỗ Vintage", "Phối lớp nhẹ"]
                                            }
                                            ```
                                            """
                                        }
                                    }
                                },
                                groundingMetadata = new
                                {
                                    groundingChunks = new object[]
                                    {
                                        new { web = new { title = "Cẩm nang Đà Lạt", uri = "https://travel.example.vn/da-lat" } },
                                        new { web = new { title = "Link không an toàn", uri = "http://insecure.example.com/bad" } },
                                        new { web = new { title = "Cẩm nang Đà Lạt trùng", uri = "https://travel.example.vn/da-lat" } }
                                    }
                                }
                            }
                        }
                    }));
                }

                return Task.FromResult(Samples.GroqContent(new
                {
                    days = new[]
                    {
                        new { date = d1, itemIds = new[] { "a1", "q1", "g1", "c1" }, explanation = "Áo trắng phối quần đen và giày trắng, thêm áo khoác cho tiết trời mát.", styleBadges = new[] { "Tông trung tính" } },
                        new { date = d2, itemIds = new[] { "a2", "q1", "g1", "c1" }, explanation = "Áo be cùng quần đen và giày trắng phù hợp ngày có mưa.", styleBadges = new[] { "Hợp trời mưa" } },
                        new { date = d3, itemIds = new[] { "a1", "q1", "g1" }, explanation = "Áo trắng kết hợp quần đen và giày trắng gọn nhẹ dạo phố.", styleBadges = new[] { "Tối giản" } }
                    }
                }));
            };

            using var client = app.CreateClient();
            using var resp = await client.PostAsJsonAsync("/api/stylist-agent/travel-pack", TravelPayload(d1, d2, d3));
            Expect(resp.StatusCode == HttpStatusCode.OK, $"Expected 200, got {resp.StatusCode}: {await resp.Content.ReadAsStringAsync()}");

            var body = await resp.Content.ReadFromJsonAsync<JsonElement>();
            Expect(body.GetProperty("status").GetString() == "ok", "Expected status ok");

            var dest = body.GetProperty("destination");
            Expect(dest.GetProperty("resolvedName").GetString() == "Đà Lạt", "Expected resolvedName Đà Lạt");
            Expect(dest.GetProperty("usedLiveSearch").GetBoolean(), "Expected usedLiveSearch true");
            var sources = dest.GetProperty("sources");
            Expect(sources.GetArrayLength() == 1, $"Expected exactly 1 valid HTTPS deduplicated source, got {sources.GetArrayLength()}");
            Expect(sources[0].GetProperty("url").GetString() == "https://travel.example.vn/da-lat", "Unexpected source url");

            var summary = body.GetProperty("packingSummary");
            Expect(summary.GetProperty("uniqueItemCount").GetInt32() == 5, $"Expected 5 unique packed items, got {summary.GetProperty("uniqueItemCount").GetInt32()}");
            Expect(summary.GetProperty("totalOutfitSlots").GetInt32() == 11, "Expected 11 total outfit slots");
            Expect(summary.GetProperty("savedItemCount").GetInt32() == 6, "Expected 6 saved items");
            Expect(summary.GetProperty("packingTips").GetArrayLength() >= 2, "Expected weather and etiquette packing tips");

            var steps = body.GetProperty("agentSteps");
            Expect(steps.GetArrayLength() == 5, $"Expected 5 agentSteps (incl. Round 2 review), got {steps.GetArrayLength()}");
            Expect(steps[0].GetProperty("toolName").GetString() == "search_destination_context", "Unexpected step 0");
            Expect(steps[0].GetProperty("status").GetString() == "ok", "Expected step 0 status ok");
            Expect(steps[3].GetProperty("toolName").GetString() == "compose_travel_capsule", "Unexpected step 3");
            Expect(steps[4].GetProperty("toolName").GetString() == "review_travel_capsule", "Unexpected step 4");

            var days = body.GetProperty("days");
            Expect(days.GetArrayLength() == 3, "Expected 3 days");
            Expect(days[0].GetProperty("occasion").GetString() == "casual", "Expected day 0 occasion casual");
            Expect(days[1].GetProperty("occasion").GetString() == "study", "Expected day 1 occasion study");
            Expect(days[2].GetProperty("occasion").GetString() == "work", "Expected day 2 occasion work");
        }));

        tests.Add(("travel-pack caches destination search for 12h without extra geocoding/search calls", async () =>
        {
            using var app = new ApiFactory();
            var d1 = DateOnly.FromDateTime(DateTime.UtcNow.AddDays(1)).ToString("yyyy-MM-dd");
            var d2 = DateOnly.FromDateTime(DateTime.UtcNow.AddDays(2)).ToString("yyyy-MM-dd");
            var d3 = DateOnly.FromDateTime(DateTime.UtcNow.AddDays(3)).ToString("yyyy-MM-dd");

            var geoCalls = 0;
            var geminiSearchCalls = 0;

            app.Reply = async (req, ct) =>
            {
                var uri = req.RequestUri!;
                if (uri.Host.Contains("geocoding-api.open-meteo.com", StringComparison.OrdinalIgnoreCase))
                {
                    geoCalls++;
                    return JsonOk(new
                    {
                        results = new[] { new { name = "Phú Quốc", country = "Việt Nam", latitude = 10.29, longitude = 103.98 } }
                    });
                }

                if (uri.Host.Contains("api.open-meteo.com", StringComparison.OrdinalIgnoreCase))
                {
                    return JsonOk(new
                    {
                        daily = new
                        {
                            time = new[] { d1, d2, d3 },
                            weather_code = new[] { 1, 1, 2 },
                            temperature_2m_max = new[] { 31.0, 31.5, 30.0 },
                            temperature_2m_min = new[] { 25.0, 25.5, 25.0 },
                            precipitation_probability_max = new[] { 10, 15, 20 }
                        }
                    });
                }

                if (uri.Host.Contains("generativelanguage.googleapis.com", StringComparison.OrdinalIgnoreCase))
                {
                    var reqBodyText = req.Content is null ? "" : await req.Content.ReadAsStringAsync(ct);
                    if (reqBodyText.Contains("google_search", StringComparison.Ordinal))
                    {
                        geminiSearchCalls++;
                        return JsonOk(new
                        {
                            candidates = new[]
                            {
                                new
                                {
                                    finishReason = "STOP",
                                    content = new { parts = new[] { new { text = "{\"vibeSummary\":\"Phú Quốc nắng ấm hợp đồ nhẹ.\",\"dressEtiquette\":null,\"suggestedConcepts\":[\"Biển & Resort\"]}" } } }
                                }
                            }
                        });
                    }
                    return JsonOk(new
                    {
                        candidates = new[]
                        {
                            new
                            {
                                finishReason = "STOP",
                                content = new
                                {
                                    parts = new[]
                                    {
                                        new
                                        {
                                            text = JsonSerializer.Serialize(new
                                            {
                                                critiqueSummary = "Giữ vali gọn.",
                                                days = new[]
                                                {
                                                    new { date = d1, itemIds = new[] { "a1", "q1", "g1" }, explanation = "Áo trắng phối quần đen và giày trắng.", styleBadges = new[] { "Tối giản" } },
                                                    new { date = d2, itemIds = new[] { "a2", "q1", "g1" }, explanation = "Áo be phối quần đen và giày trắng.", styleBadges = new[] { "Tối giản" } },
                                                    new { date = d3, itemIds = new[] { "a1", "q1", "g1" }, explanation = "Áo trắng cùng quần đen và giày trắng.", styleBadges = new[] { "Tối giản" } }
                                                },
                                                missingItemHints = Array.Empty<string>()
                                            })
                                        }
                                    }
                                }
                            }
                        }
                    });
                }

                return Samples.GroqContent(new
                {
                    days = new[]
                    {
                        new { date = d1, itemIds = new[] { "a1", "q1", "g1" }, explanation = "Áo trắng phối quần đen và giày trắng.", styleBadges = new[] { "Tối giản" } },
                        new { date = d2, itemIds = new[] { "a2", "q1", "g1" }, explanation = "Áo be phối quần đen và giày trắng.", styleBadges = new[] { "Tối giản" } },
                        new { date = d3, itemIds = new[] { "a1", "q1", "g1" }, explanation = "Áo trắng cùng quần đen và giày trắng.", styleBadges = new[] { "Tối giản" } }
                    }
                });
            };

            using var client = app.CreateClient();
            using var first = await client.PostAsJsonAsync("/api/stylist-agent/travel-pack", TravelPayload(d1, d2, d3, "Phú Quốc"));
            Expect(first.StatusCode == HttpStatusCode.OK, "First travel-pack failed");
            using var second = await client.PostAsJsonAsync("/api/stylist-agent/travel-pack", TravelPayload(d1, d2, d3, "Phú Quốc"));
            Expect(second.StatusCode == HttpStatusCode.OK, "Second travel-pack failed");

            Expect(geoCalls == 1, $"Expected 1 geocoding call due to 12h cache, got {geoCalls}");
            Expect(geminiSearchCalls == 1, $"Expected 1 Gemini search call due to 12h cache, got {geminiSearchCalls}");

            var body2 = await second.Content.ReadFromJsonAsync<JsonElement>();
            Expect(body2.GetProperty("agentSteps")[0].GetProperty("status").GetString() == "cached", "Expected cached status on second call");
        }));

        tests.Add(("travel-pack falls back gracefully when geocoding and gemini search fail without leaking raw errors", async () =>
        {
            using var app = new ApiFactory();
            var d1 = DateOnly.FromDateTime(DateTime.UtcNow.AddDays(1)).ToString("yyyy-MM-dd");
            var d2 = DateOnly.FromDateTime(DateTime.UtcNow.AddDays(2)).ToString("yyyy-MM-dd");
            var d3 = DateOnly.FromDateTime(DateTime.UtcNow.AddDays(3)).ToString("yyyy-MM-dd");

            app.Reply = (req, _) =>
            {
                var uri = req.RequestUri!;
                if (uri.Host.Contains("geocoding-api.open-meteo.com", StringComparison.OrdinalIgnoreCase))
                    return Task.FromResult(new HttpResponseMessage(HttpStatusCode.BadGateway) { Content = new StringContent("GEO_SECRET_BODY") });

                if (uri.Host.Contains("generativelanguage.googleapis.com", StringComparison.OrdinalIgnoreCase))
                    return Task.FromResult(new HttpResponseMessage(HttpStatusCode.TooManyRequests) { Content = new StringContent("GEMINI_QUOTA_SECRET_BODY") });

                if (uri.Host.Contains("api.open-meteo.com", StringComparison.OrdinalIgnoreCase))
                {
                    return Task.FromResult(JsonOk(new
                    {
                        daily = new
                        {
                            time = new[] { d1, d2, d3 },
                            weather_code = new[] { 2, 2, 2 },
                            temperature_2m_max = new[] { 29.0, 29.0, 29.0 },
                            temperature_2m_min = new[] { 23.0, 23.0, 23.0 },
                            precipitation_probability_max = new[] { 20, 20, 20 }
                        }
                    }));
                }

                return Task.FromResult(Samples.GroqContent(new
                {
                    days = new[]
                    {
                        new { date = d1, itemIds = new[] { "a1", "q1", "g1" }, explanation = "Áo trắng phối quần đen và giày trắng.", styleBadges = new[] { "Tối giản" } },
                        new { date = d2, itemIds = new[] { "a2", "q1", "g1" }, explanation = "Áo be phối quần đen và giày trắng.", styleBadges = new[] { "Tối giản" } },
                        new { date = d3, itemIds = new[] { "a1", "q1", "g1" }, explanation = "Áo trắng phối quần đen và giày trắng.", styleBadges = new[] { "Tối giản" } }
                    }
                }));
            };

            using var client = app.CreateClient();
            using var resp = await client.PostAsJsonAsync("/api/stylist-agent/travel-pack", TravelPayload(d1, d2, d3, "Hội An"));
            Expect(resp.StatusCode == HttpStatusCode.OK, $"Expected fallback 200, got {resp.StatusCode}");

            var raw = await resp.Content.ReadAsStringAsync();
            Expect(!raw.Contains("GEO_SECRET_BODY", StringComparison.Ordinal), "Geo raw error leaked");
            Expect(!raw.Contains("GEMINI_QUOTA_SECRET_BODY", StringComparison.Ordinal), "Gemini raw error leaked");

            var body = JsonDocument.Parse(raw).RootElement;
            var dest = body.GetProperty("destination");
            Expect(dest.GetProperty("resolvedName").GetString() == "Hội An", "Expected built-in VN dictionary match Hội An");
            Expect(dest.GetProperty("coordinates").GetProperty("latitude").GetDouble() > 15.0, "Expected fallback Hội An coordinates");
            Expect(!dest.GetProperty("usedLiveSearch").GetBoolean(), "Expected usedLiveSearch false");
            Expect(body.GetProperty("agentSteps")[0].GetProperty("status").GetString() == "fallback", "Expected step 0 fallback status");
        }));

        tests.Add(("travel-pack swap-day reuses preferred packed items and skips excluded outfits", async () =>
        {
            using var app = new ApiFactory();
            var d1 = DateOnly.FromDateTime(DateTime.UtcNow.AddDays(1)).ToString("yyyy-MM-dd");

            app.Reply = (req, _) =>
            {
                if (req.RequestUri!.Host.Contains("api.open-meteo.com", StringComparison.OrdinalIgnoreCase))
                {
                    return Task.FromResult(JsonOk(new
                    {
                        daily = new
                        {
                            time = new[] { d1 },
                            weather_code = new[] { 2 },
                            temperature_2m_max = new[] { 24.0 },
                            temperature_2m_min = new[] { 16.0 },
                            precipitation_probability_max = new[] { 15 }
                        }
                    }));
                }

                return Task.FromResult(Samples.GroqContent(new
                {
                    candidates = new[]
                    {
                        new { itemIds = new[] { "a1", "q1", "g1" }, explanation = "Bộ cũ.", styleBadges = new[] { "Tối giản" } },
                        new { itemIds = new[] { "a2", "q1", "g1", "c1" }, explanation = "Áo be phối quần đen, giày trắng và áo khoác nâu gọn nhẹ.", styleBadges = new[] { "Dễ phối lớp" } }
                    }
                }));
            };

            using var client = app.CreateClient();
            using var resp = await client.PostAsJsonAsync("/api/stylist-agent/travel-pack/swap-day", new
            {
                destination = "Đà Lạt",
                location = new { latitude = 11.94, longitude = 108.45 },
                targetDay = new { date = d1, occasion = "casual", note = "Cà phê sáng" },
                concepts = new[] { "Cà phê gỗ Vintage" },
                currentItemIds = new[] { "a1", "q1", "g1" },
                preferredPackedItemIds = new[] { "q1", "g1", "c1" },
                excludedOutfits = Array.Empty<string[]>(),
                items = new[]
                {
                    new { itemId = "a1", name = "Áo sơ mi trắng", category = "top", colors = new[] { "white" } },
                    new { itemId = "a2", name = "Áo len be", category = "top", colors = new[] { "beige" } },
                    new { itemId = "q1", name = "Quần tây đen", category = "pants", colors = new[] { "black" } },
                    new { itemId = "g1", name = "Giày sneaker trắng", category = "shoes", colors = new[] { "white" } },
                    new { itemId = "c1", name = "Áo khoác nâu", category = "outerwear", colors = new[] { "brown" } }
                }
            });

            Expect(resp.StatusCode == HttpStatusCode.OK, $"Expected 200, got {resp.StatusCode}: {await resp.Content.ReadAsStringAsync()}");
            var body = await resp.Content.ReadFromJsonAsync<JsonElement>();
            Expect(body.GetProperty("status").GetString() == "ok", "Expected status ok");
            var day = body.GetProperty("day");
            Expect(day.GetProperty("itemIds")[0].GetString() == "a2", "Expected excluded current outfit skipped in favor of a2");
            Expect(body.GetProperty("agentSteps").GetArrayLength() == 2, "Expected 2 agentSteps on swap-day");
        }));

        tests.Add(("travel-pack validates inputs (400/422), rejects invented IDs (502), enforces auth (401) and rate limit (429)", async () =>
        {
            var d1 = DateOnly.FromDateTime(DateTime.UtcNow.AddDays(1)).ToString("yyyy-MM-dd");
            var d2 = DateOnly.FromDateTime(DateTime.UtcNow.AddDays(2)).ToString("yyyy-MM-dd");
            var d3 = DateOnly.FromDateTime(DateTime.UtcNow.AddDays(3)).ToString("yyyy-MM-dd");

            using (var app = new ApiFactory())
            {
                using var client = app.CreateClient();

                // Blank destination -> 400
                using var badDest = await client.PostAsJsonAsync("/api/stylist-agent/travel-pack", TravelPayload(d1, d2, d3, "   "));
                Expect(badDest.StatusCode == HttpStatusCode.BadRequest, $"Expected 400 for blank destination, got {badDest.StatusCode}");

                // 2 days -> 400
                using var twoDays = await client.PostAsJsonAsync("/api/stylist-agent/travel-pack", new
                {
                    destination = "Đà Lạt",
                    days = new[] { new { date = d1, occasion = "casual" }, new { date = d2, occasion = "casual" } },
                    items = new[] { new { itemId = "a1", name = "Áo", category = "top" }, new { itemId = "q1", name = "Quần", category = "pants" } }
                });
                Expect(twoDays.StatusCode == HttpStatusCode.BadRequest, $"Expected 400 for 2 days, got {twoDays.StatusCode}");

                // Too many concepts -> 400
                using var tooManyConcepts = await client.PostAsJsonAsync("/api/stylist-agent/travel-pack", new
                {
                    destination = "Đà Lạt",
                    concepts = new[] { "c1", "c2", "c3", "c4", "c5", "c6" },
                    days = new[]
                    {
                        new { date = d1, occasion = "casual" },
                        new { date = d2, occasion = "casual" },
                        new { date = d3, occasion = "casual" }
                    },
                    items = new[] { new { itemId = "a1", name = "Áo", category = "top" }, new { itemId = "q1", name = "Quần", category = "pants" } }
                });
                Expect(tooManyConcepts.StatusCode == HttpStatusCode.BadRequest, $"Expected 400 for 6 concepts, got {tooManyConcepts.StatusCode}");

                // Insufficient wardrobe -> 422
                using var insufficient = await client.PostAsJsonAsync("/api/stylist-agent/travel-pack", new
                {
                    destination = "Đà Lạt",
                    days = new[]
                    {
                        new { date = d1, occasion = "casual" },
                        new { date = d2, occasion = "casual" },
                        new { date = d3, occasion = "casual" }
                    },
                    items = new[] { new { itemId = "a1", name = "Áo", category = "top" } }
                });
                Expect((int)insufficient.StatusCode == 422, $"Expected 422 for insufficient wardrobe, got {insufficient.StatusCode}");

                // Invented ID -> 502
                app.Reply = (req, _) =>
                {
                    if (req.RequestUri!.Host.Contains("open-meteo.com", StringComparison.OrdinalIgnoreCase))
                        return Task.FromResult(new HttpResponseMessage(HttpStatusCode.NotFound));
                    if (req.RequestUri!.Host.Contains("generativelanguage.googleapis.com", StringComparison.OrdinalIgnoreCase))
                        return Task.FromResult(new HttpResponseMessage(HttpStatusCode.TooManyRequests));
                    return Task.FromResult(Samples.GroqContent(new
                    {
                        days = new[]
                        {
                            new { date = d1, itemIds = new[] { "fake-id", "q1", "g1" }, explanation = "Bộ đồ.", styleBadges = Array.Empty<string>() },
                            new { date = d2, itemIds = new[] { "a1", "q1", "g1" }, explanation = "Bộ đồ.", styleBadges = Array.Empty<string>() },
                            new { date = d3, itemIds = new[] { "a2", "q1", "g1" }, explanation = "Bộ đồ.", styleBadges = Array.Empty<string>() }
                        }
                    }));
                };
                using var invented = await client.PostAsJsonAsync("/api/stylist-agent/travel-pack", TravelPayload(d1, d2, d3));
                Expect(invented.StatusCode == HttpStatusCode.BadGateway, $"Expected 502 for invented ID, got {invented.StatusCode}");
            }

            // Auth required -> 401
            using (var rsa = RSA.Create(2048))
            using (var authApp = new ApiFactory { RequireAuth = true, SigningKey = new RsaSecurityKey(rsa) { KeyId = "k1" } })
            using (var authClient = authApp.CreateClient())
            {
                using var unauth = await authClient.PostAsJsonAsync("/api/stylist-agent/travel-pack", TravelPayload(d1, d2, d3));
                Expect(unauth.StatusCode == HttpStatusCode.Unauthorized, $"Expected 401 when auth required, got {unauth.StatusCode}");
            }

            // Standard rate limit -> 429
            using (var rlApp = new ApiFactory { StandardRateLimit = 1 })
            using (var rlClient = rlApp.CreateClient())
            {
                rlApp.Reply = (_, _) => Task.FromResult(new HttpResponseMessage(HttpStatusCode.BadGateway));
                using var first = await rlClient.PostAsJsonAsync("/api/stylist-agent/travel-pack", new
                {
                    destination = "Đà Lạt",
                    days = new[] { new { date = d1, occasion = "casual" }, new { date = d2, occasion = "casual" }, new { date = d3, occasion = "casual" } },
                    items = new[] { new { itemId = "a1", name = "Áo", category = "top" } }
                });
                using var second = await rlClient.PostAsJsonAsync("/api/stylist-agent/travel-pack", new
                {
                    destination = "Đà Lạt",
                    days = new[] { new { date = d1, occasion = "casual" }, new { date = d2, occasion = "casual" }, new { date = d3, occasion = "casual" } },
                    items = new[] { new { itemId = "a1", name = "Áo", category = "top" } }
                });
                Expect(second.StatusCode == HttpStatusCode.TooManyRequests, $"Expected 429 on second call, got {second.StatusCode}");
            }
        }));

        tests.Add(("admin overview exposes weather:met-no, search:gemini-grounding, and search:open-meteo-geo", async () =>
        {
            using var rsa = RSA.Create(2048);
            var key = new RsaSecurityKey(rsa) { KeyId = "k1" };
            using var app = new ApiFactory
            {
                RequireAuth = true,
                SigningKey = key,
                AdminAllowedEmails = ["admin@closetmind.test"]
            };

            var d1 = DateOnly.FromDateTime(DateTime.UtcNow.AddDays(1)).ToString("yyyy-MM-dd");
            var d2 = DateOnly.FromDateTime(DateTime.UtcNow.AddDays(2)).ToString("yyyy-MM-dd");
            var d3 = DateOnly.FromDateTime(DateTime.UtcNow.AddDays(3)).ToString("yyyy-MM-dd");

            app.Reply = (req, _) =>
            {
                var uri = req.RequestUri!;
                if (uri.Host.Contains("geocoding-api.open-meteo.com", StringComparison.OrdinalIgnoreCase))
                    return Task.FromResult(JsonOk(new { results = new[] { new { name = "Sa Pa", country = "Việt Nam", latitude = 22.34, longitude = 103.84 } } }));
                if (uri.Host.Contains("generativelanguage.googleapis.com", StringComparison.OrdinalIgnoreCase))
                    return Task.FromResult(new HttpResponseMessage(HttpStatusCode.TooManyRequests) { Content = new StringContent("SECRET_SEARCH_ERR") });
                if (uri.Host.Contains("api.open-meteo.com", StringComparison.OrdinalIgnoreCase))
                    return Task.FromResult(new HttpResponseMessage(HttpStatusCode.ServiceUnavailable));
                if (uri.Host.Contains("api.met.no", StringComparison.OrdinalIgnoreCase))
                {
                    return Task.FromResult(JsonOk(new
                    {
                        properties = new
                        {
                            timeseries = new[]
                            {
                                new
                                {
                                    time = $"{d1}T05:00:00Z",
                                    data = new
                                    {
                                        instant = new { details = new { air_temperature = 16.0 } },
                                        next_6_hours = new { summary = new { symbol_code = "cloudy" }, details = new { precipitation_amount = 0.0 } }
                                    }
                                }
                            }
                        }
                    }));
                }

                return Task.FromResult(Samples.GroqContent(new
                {
                    days = new[]
                    {
                        new { date = d1, itemIds = new[] { "a1", "q1", "g1" }, explanation = "Áo trắng phối quần đen và giày trắng.", styleBadges = new[] { "Tối giản" } },
                        new { date = d2, itemIds = new[] { "a2", "q1", "g1" }, explanation = "Áo be phối quần đen và giày trắng.", styleBadges = new[] { "Tối giản" } },
                        new { date = d3, itemIds = new[] { "a1", "q1", "g1" }, explanation = "Áo trắng phối quần đen và giày trắng.", styleBadges = new[] { "Tối giản" } }
                    }
                }));
            };

            using var userClient = app.CreateClient();
            userClient.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue("Bearer", MintJwt(key, "u1", "u@test.com", true));
            using var packResp = await userClient.PostAsJsonAsync("/api/stylist-agent/travel-pack", TravelPayload(d1, d2, d3, "Sa Pa"));
            Expect(packResp.StatusCode == HttpStatusCode.OK, $"Travel pack failed: {packResp.StatusCode}");

            using var adminClient = app.CreateClient();
            adminClient.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue("Bearer", MintJwt(key, "a1", "admin@closetmind.test", true));
            using var overviewResp = await adminClient.GetAsync("/api/admin/overview");
            Expect(overviewResp.StatusCode == HttpStatusCode.OK, $"Admin overview failed: {overviewResp.StatusCode}");

            var rawJson = await overviewResp.Content.ReadAsStringAsync();
            Expect(!rawJson.Contains("SECRET_SEARCH_ERR", StringComparison.Ordinal), "Search raw error leaked");

            var providers = JsonDocument.Parse(rawJson).RootElement.GetProperty("providers").EnumerateArray().ToList();
            var metNo = providers.Single(p => p.GetProperty("group").GetString() == "weather" && p.GetProperty("name").GetString() == "met-no");
            Expect(metNo.GetProperty("priority").GetInt32() == 2, "Expected met-no priority 2");
            Expect(metNo.GetProperty("status").GetString() == "healthy", $"Expected met-no healthy, got {metNo.GetProperty("status")}");

            var gemSearch = providers.Single(p => p.GetProperty("group").GetString() == "search" && p.GetProperty("name").GetString() == "gemini-grounding");
            Expect(gemSearch.GetProperty("priority").GetInt32() == 1, "Expected gemini-grounding priority 1");
            Expect(gemSearch.GetProperty("status").GetString() == "degraded", $"Expected gemini-grounding degraded, got {gemSearch.GetProperty("status")}");

            var geoSearch = providers.Single(p => p.GetProperty("group").GetString() == "search" && p.GetProperty("name").GetString() == "open-meteo-geo");
            Expect(geoSearch.GetProperty("priority").GetInt32() == 2, "Expected open-meteo-geo priority 2");
            Expect(geoSearch.GetProperty("status").GetString() == "healthy", $"Expected open-meteo-geo healthy, got {geoSearch.GetProperty("status")}");
        }));

        tests.Add(("travel-pack supports >14d seasonal mode, 5D LLM destination fallback, missingItemHints, and swap ranking", async () =>
        {
            using var app = new ApiFactory();
            var d1 = DateOnly.FromDateTime(DateTime.UtcNow.AddDays(30)).ToString("yyyy-MM-dd");
            var d2 = DateOnly.FromDateTime(DateTime.UtcNow.AddDays(31)).ToString("yyyy-MM-dd");
            var d3 = DateOnly.FromDateTime(DateTime.UtcNow.AddDays(32)).ToString("yyyy-MM-dd");

            var openMeteoWeatherCalls = 0;
            app.Reply = async (req, ct) =>
            {
                var uri = req.RequestUri!;
                if (uri.Host.Contains("geocoding-api.open-meteo.com", StringComparison.OrdinalIgnoreCase))
                {
                    return JsonOk(new { results = new[] { new { name = "Tokyo", country = "Nhật Bản", latitude = 35.68, longitude = 139.76 } } });
                }
                if (uri.Host.Contains("api.open-meteo.com", StringComparison.OrdinalIgnoreCase))
                {
                    openMeteoWeatherCalls++;
                    return JsonOk(new { });
                }
                if (uri.Host.Contains("generativelanguage.googleapis.com", StringComparison.OrdinalIgnoreCase))
                {
                    var body = req.Content is null ? "" : await req.Content.ReadAsStringAsync(ct);
                    if (body.Contains("google_search", StringComparison.Ordinal))
                        return new HttpResponseMessage(HttpStatusCode.Forbidden);

                    return JsonOk(new
                    {
                        candidates = new[]
                        {
                            new
                            {
                                finishReason = "STOP",
                                content = new
                                {
                                    parts = new[]
                                    {
                                        new
                                        {
                                            text = JsonSerializer.Serialize(new
                                            {
                                                critiqueSummary = "Tối ưu vali.",
                                                days = new[]
                                                {
                                                    new { date = d1, itemIds = new[] { "a1", "q1", "g1", "c1" }, explanation = "Áo sơ mi trắng phối quần tây đen và giày sneaker trắng cùng áo khoác nâu.", styleBadges = new[] { "Tối giản" } },
                                                    new { date = d2, itemIds = new[] { "a2", "q1", "g1", "c1" }, explanation = "Áo len be phối quần tây đen và giày sneaker trắng cùng áo khoác nâu.", styleBadges = new[] { "Phối lớp" } },
                                                    new { date = d3, itemIds = new[] { "a1", "q1", "g1" }, explanation = "Áo sơ mi trắng phối quần tây đen và giày sneaker trắng.", styleBadges = new[] { "Tối giản" } }
                                                },
                                                missingItemHints = new[] { "Nên mang thêm khăn choàng mỏng cho buổi tối gió." }
                                            })
                                        }
                                    }
                                }
                            }
                        }
                    });
                }

                // Groq handles 5D seasonal destination synthesis + Round 1 compose
                var groqBody = req.Content is null ? "" : await req.Content.ReadAsStringAsync(ct);
                if (groqBody.Contains("destination_seasonal_profile", StringComparison.Ordinal) ||
                    groqBody.Contains("travelWindow", StringComparison.Ordinal))
                {
                    return Samples.GroqContent(new
                    {
                        vibeSummary = "Tokyo mùa thu mát mẻ, đường phố gọn gàng hợp phối lớp tông trầm.",
                        dressEtiquette = "Ưu tiên giày đi bộ êm và trang phục lịch sự khi vào đền.",
                        suggestedConcepts = new[] { "Thu tối giản", "Đi bộ nhiều" },
                        climateNuance = "Ngày mát 16-20°C, tối se lạnh 10-12°C.",
                        terrainAndFootwear = "Đi bộ nhiều qua các ga tàu, ưu tiên sneaker êm.",
                        culturalDressCode = "Kín đáo khi thăm đền chùa.",
                        photoPalette = new[] { "trắng", "be", "nâu" },
                        essentialHints = new[] { "Áo khoác nhẹ", "Giày đi bộ" }
                    });
                }

                return Samples.GroqContent(new
                {
                    strategy = "Giữ vali minimal.",
                    days = new[]
                    {
                        new { date = d1, itemIds = new[] { "a1", "q1", "g1" }, explanation = "Áo sơ mi trắng phối quần tây đen và giày sneaker trắng.", styleBadges = new[] { "Tối giản" } },
                        new { date = d2, itemIds = new[] { "a2", "q1", "g1" }, explanation = "Áo len be phối quần tây đen và giày sneaker trắng.", styleBadges = new[] { "Tối giản" } },
                        new { date = d3, itemIds = new[] { "a1", "q1", "g1" }, explanation = "Áo sơ mi trắng phối quần tây đen và giày sneaker trắng.", styleBadges = new[] { "Tối giản" } }
                    },
                    missingItemHints = Array.Empty<string>()
                });
            };

            var reqObj = JsonSerializer.SerializeToNode(TravelPayload(d1, d2, d3, "Tokyo"))!;
            reqObj["packingMode"] = "minimal";
            using var client = app.CreateClient();
            using var resp = await client.PostAsJsonAsync("/api/stylist-agent/travel-pack", reqObj);
            Expect(resp.StatusCode == HttpStatusCode.OK, $"Expected 200 for >14d travel pack, got {resp.StatusCode}: {await resp.Content.ReadAsStringAsync()}");
            Expect(openMeteoWeatherCalls == 0, "Expected >14d trip to skip Open-Meteo daily forecast call");

            var body = await resp.Content.ReadFromJsonAsync<JsonElement>();
            var dest = body.GetProperty("destination");
            Expect(!dest.GetProperty("usedLiveSearch").GetBoolean(), "Expected usedLiveSearch false when grounding returned 403");
            Expect(dest.TryGetProperty("travelProfile", out var tp) && tp.GetProperty("photoPalette").GetArrayLength() == 3, "Missing 5D travelProfile from LLM synthesis");
            var tips = body.GetProperty("packingSummary").GetProperty("packingTips").EnumerateArray().Select(x => x.GetString()!).ToArray();
            Expect(tips.Any(t => t.Contains("khăn choàng", StringComparison.OrdinalIgnoreCase)), "Missing missingItemHints in packingTips");
            Expect(body.GetProperty("agentSteps")[1].GetProperty("status").GetString() == "seasonal", "Expected seasonal status on >14d trip");
        }));

        tests.Add(("travel-pack destination cache respects userNeeds & month, ignores malformed search, avoids caching last-resort fallback, and avoids 'hue' false match", async () =>
        {
            using var app = new ApiFactory { EnableSecondPassReview = false };
            var d1 = DateOnly.FromDateTime(DateTime.UtcNow.AddDays(1)).ToString("yyyy-MM-dd");
            var d2 = DateOnly.FromDateTime(DateTime.UtcNow.AddDays(2)).ToString("yyyy-MM-dd");
            var d3 = DateOnly.FromDateTime(DateTime.UtcNow.AddDays(3)).ToString("yyyy-MM-dd");

            var searchCalls = 0;
            var returnBadSearchOnce = true;
            app.Reply = async (req, ct) =>
            {
                var uri = req.RequestUri!;
                if (uri.Host.Contains("geocoding-api.open-meteo.com", StringComparison.OrdinalIgnoreCase))
                    return new HttpResponseMessage(HttpStatusCode.ServiceUnavailable);
                if (uri.Host.Contains("api.open-meteo.com", StringComparison.OrdinalIgnoreCase))
                    return new HttpResponseMessage(HttpStatusCode.ServiceUnavailable);

                if (uri.Host.Contains("generativelanguage.googleapis.com", StringComparison.OrdinalIgnoreCase))
                {
                    var body = req.Content is null ? "" : await req.Content.ReadAsStringAsync(ct);
                    if (body.Contains("google_search", StringComparison.Ordinal))
                    {
                        searchCalls++;
                        if (returnBadSearchOnce)
                        {
                            returnBadSearchOnce = false;
                            return JsonOk(new
                            {
                                candidates = new[] { new { finishReason = "STOP", content = new { parts = new[] { new { text = "not-json-at-all" } } } } }
                            });
                        }
                        return new HttpResponseMessage(HttpStatusCode.ServiceUnavailable);
                    }
                    return new HttpResponseMessage(HttpStatusCode.ServiceUnavailable);
                }

                var groqBody = req.Content is null ? "" : await req.Content.ReadAsStringAsync(ct);
                if (groqBody.Contains("destination_seasonal_profile", StringComparison.Ordinal) ||
                    groqBody.Contains("travelWindow", StringComparison.Ordinal))
                {
                    return new HttpResponseMessage(HttpStatusCode.ServiceUnavailable);
                }

                return Samples.GroqContent(new
                {
                    days = new[]
                    {
                        new { date = d1, itemIds = new[] { "a1", "q1", "g1" }, explanation = "Áo sơ mi trắng phối quần tây đen và giày sneaker trắng.", styleBadges = new[] { "Tối giản" } },
                        new { date = d2, itemIds = new[] { "a2", "q1", "g1" }, explanation = "Áo len be phối quần tây đen và giày sneaker trắng.", styleBadges = new[] { "Tối giản" } },
                        new { date = d3, itemIds = new[] { "a1", "q1", "g1" }, explanation = "Áo sơ mi trắng phối quần tây đen và giày sneaker trắng.", styleBadges = new[] { "Tối giản" } }
                    }
                });
            };

            using var client = app.CreateClient();
            var p1 = JsonSerializer.SerializeToNode(TravelPayload(d1, d2, d3, "Bluehue City"))!;
            p1["userNeeds"] = "đi chùa";
            using var r1 = await client.PostAsJsonAsync("/api/stylist-agent/travel-pack", p1);
            Expect(r1.StatusCode == HttpStatusCode.OK, "First Bluehue call failed");
            var b1 = await r1.Content.ReadFromJsonAsync<JsonElement>();
            Expect(!b1.GetProperty("destination").GetProperty("usedLiveSearch").GetBoolean(),
                "Malformed search JSON must NOT set usedLiveSearch=true");
            Expect(b1.GetProperty("destination").GetProperty("resolvedName").GetString() == "Bluehue City",
                "'Bluehue City' falsely matched 'hue' in VietnamDestinations");

            // Call again with identical payload: last-resort fallback must NOT be cached -> searchCalls increments!
            using var r2 = await client.PostAsJsonAsync("/api/stylist-agent/travel-pack", p1);
            Expect(r2.StatusCode == HttpStatusCode.OK, "Second Bluehue call failed");
            Expect(searchCalls == 2, $"Expected last-resort fallback not to be cached (searchCalls={searchCalls})");
        }));

        tests.Add(("travel-pack swap-day ranks preferredPacked & non-adjacent first, storm triggers rain tip, and Round 2 failure falls back cleanly", async () =>
        {
            using var app = new ApiFactory { CritiqueProviderOrder = ["gemini"] };
            var d1 = DateOnly.FromDateTime(DateTime.UtcNow.AddDays(1)).ToString("yyyy-MM-dd");
            var d2 = DateOnly.FromDateTime(DateTime.UtcNow.AddDays(2)).ToString("yyyy-MM-dd");
            var d3 = DateOnly.FromDateTime(DateTime.UtcNow.AddDays(3)).ToString("yyyy-MM-dd");

            app.Reply = async (req, ct) =>
            {
                var uri = req.RequestUri!;
                if (uri.Host.Contains("geocoding-api.open-meteo.com", StringComparison.OrdinalIgnoreCase))
                    return JsonOk(new { results = new[] { new { name = "Đà Lạt", country = "Việt Nam", latitude = 11.94, longitude = 108.45 } } });
                if (uri.Host.Contains("api.open-meteo.com", StringComparison.OrdinalIgnoreCase))
                {
                    return JsonOk(new
                    {
                        daily = new
                        {
                            time = new[] { d1, d2, d3 },
                            weather_code = new[] { 95, 1, 2 }, // 95 => "storm"
                            temperature_2m_max = new[] { 22.0, 23.0, 24.0 },
                            temperature_2m_min = new[] { 15.0, 15.0, 16.0 }
                        }
                    });
                }
                if (uri.Host.Contains("generativelanguage.googleapis.com", StringComparison.OrdinalIgnoreCase))
                    return new HttpResponseMessage(HttpStatusCode.BadGateway);

                var bodyText = req.Content is null ? "" : await req.Content.ReadAsStringAsync(ct);
                if (bodyText.Contains("draftPlan", StringComparison.Ordinal))
                    return new HttpResponseMessage(HttpStatusCode.BadGateway);

                return Samples.GroqContent(new
                {
                    days = new[]
                    {
                        new { date = d1, itemIds = new[] { "a1", "q1", "g1" }, explanation = "Áo sơ mi trắng phối quần tây đen và giày sneaker trắng.", styleBadges = new[] { "Tối giản" } },
                        new { date = d2, itemIds = new[] { "a2", "q1", "g1" }, explanation = "Áo len be phối quần tây đen và giày sneaker trắng.", styleBadges = new[] { "Tối giản" } },
                        new { date = d3, itemIds = new[] { "a1", "q1", "g1" }, explanation = "Áo sơ mi trắng phối quần tây đen và giày sneaker trắng.", styleBadges = new[] { "Tối giản" } }
                    }
                });
            };

            using var client = app.CreateClient();
            using var packResp = await client.PostAsJsonAsync("/api/stylist-agent/travel-pack", TravelPayload(d1, d2, d3, "Đà Lạt"));
            Expect(packResp.StatusCode == HttpStatusCode.OK, "Expected 200 even when Round 2 critique returns 502");
            var packBody = await packResp.Content.ReadFromJsonAsync<JsonElement>();
            Expect(packBody.GetProperty("agentSteps")[4].GetProperty("status").GetString() == "fallback", "Expected step 4 status fallback on Round 2 failure");
            var tips = packBody.GetProperty("packingSummary").GetProperty("packingTips").EnumerateArray().Select(x => x.GetString()!).ToArray();
            Expect(tips.Any(t => t.Contains("mưa hoặc dông", StringComparison.OrdinalIgnoreCase)), "Expected rain/storm tip for WMO storm code 95");

            // Now test SwapTravelDay ranking: candidate 0 repeats prevDay full set; candidate 1 uses preferredPacked without repeating prevDay
            app.Reply = (_, _) => Task.FromResult(Samples.GroqContent(new
            {
                strategy = "Chọn bộ mới.",
                candidates = new[]
                {
                    new { itemIds = new[] { "a1", "q1", "g1" }, explanation = "Áo sơ mi trắng phối quần tây đen và giày sneaker trắng.", styleBadges = new[] { "Tối giản" } },
                    new { itemIds = new[] { "a2", "q1", "g1", "c1" }, explanation = "Áo len be phối quần tây đen và giày sneaker trắng cùng áo khoác nâu.", styleBadges = new[] { "Phối lớp" } }
                }
            }));

            var swapBody = new
            {
                destination = "Đà Lạt",
                packingMode = "minimal",
                targetDay = new { date = d2, occasion = "casual" },
                currentItemIds = new[] { "a1", "q2", "g1" },
                preferredPackedItemIds = new[] { "q1", "g1", "c1" },
                excludedOutfits = new[] { new[] { "a1", "q2", "g1" } },
                previousDayItemIds = new[] { "a1", "q1", "g1" },
                items = new object[]
                {
                    new { itemId = "a1", name = "Áo sơ mi trắng", category = "top", colors = new[] { "white" } },
                    new { itemId = "a2", name = "Áo len be", category = "top", colors = new[] { "beige" } },
                    new { itemId = "q1", name = "Quần tây đen", category = "pants", colors = new[] { "black" } },
                    new { itemId = "q2", name = "Quần kaki be", category = "pants", colors = new[] { "beige" } },
                    new { itemId = "g1", name = "Giày sneaker trắng", category = "shoes", colors = new[] { "white" } },
                    new { itemId = "c1", name = "Áo khoác nâu", category = "outerwear", colors = new[] { "brown" } }
                }
            };
            using var swapResp = await client.PostAsJsonAsync("/api/stylist-agent/travel-pack/swap-day", swapBody);
            Expect(swapResp.StatusCode == HttpStatusCode.OK, $"Swap failed: {swapResp.StatusCode}");
            var swapJson = await swapResp.Content.ReadFromJsonAsync<JsonElement>();
            var chosenIds = swapJson.GetProperty("day").GetProperty("itemIds").EnumerateArray().Select(x => x.GetString()!).ToArray();
            Expect(chosenIds.Contains("a2") && chosenIds.Contains("c1"), "Swap ranking did not prefer non-adjacent + preferredPacked candidate");
        }));
    }

    private static HttpResponseMessage JsonOk(object value) => new(HttpStatusCode.OK)
    {
        Content = JsonContent.Create(value)
    };

    private static object TravelPayload(string d1, string d2, string d3, string destination = "Đà Lạt") => new
    {
        destination,
        concepts = new[] { "Cà phê gỗ Vintage" },
        userNeeds = "Chụp ảnh quán cà phê và giữ ấm buổi tối",
        stylePreset = "minimalist",
        days = new[]
        {
            new { date = d1, occasion = "casual", note = "Dạo hồ Xuân Hương" },
            new { date = d2, occasion = "study", note = "Tham quan bảo tàng" },
            new { date = d3, occasion = "work", note = "Gặp đối tác cà phê" }
        },
        items = new[]
        {
            new { itemId = "a1", name = "Áo sơ mi trắng", category = "top", colors = new[] { "white" } },
            new { itemId = "a2", name = "Áo len be", category = "top", colors = new[] { "beige" } },
            new { itemId = "q1", name = "Quần tây đen", category = "pants", colors = new[] { "black" } },
            new { itemId = "g1", name = "Giày sneaker trắng", category = "shoes", colors = new[] { "white" } },
            new { itemId = "c1", name = "Áo khoác nâu", category = "outerwear", colors = new[] { "brown" } }
        }
    };

    private static string MintJwt(SecurityKey key, string uid, string email, bool emailVerified)
    {
        var handler = new JsonWebTokenHandler();
        return handler.CreateToken(new SecurityTokenDescriptor
        {
            Issuer = "https://securetoken.google.com/closetmind-test",
            Audience = "closetmind-test",
            Expires = DateTime.UtcNow.AddMinutes(30),
            Claims = new Dictionary<string, object>
            {
                ["sub"] = uid,
                ["user_id"] = uid,
                ["email"] = email,
                ["email_verified"] = emailVerified
            },
            SigningCredentials = new SigningCredentials(key, SecurityAlgorithms.RsaSha256)
        });
    }

    private static void Expect(bool condition, string message)
    {
        if (!condition) throw new Exception(message);
    }
}
