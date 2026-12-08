using System.Net;
using System.Net.Http.Json;
using System.Text.Json;
using System.Text.Json.Nodes;
using ClosetMind.Application.Services;

internal static class LlmFallbackChecks
{
    public static void Add(List<(string Name, Func<Task> Run)> tests)
    {
        tests.Add(("llm fallback: Groq 429 falls back once to Gemini for suggestions, preferences, and weekly", async () =>
        {
            using var app = new ApiFactory();
            var hosts = new List<string>();
            app.Reply = (request, _) =>
            {
                var host = request.RequestUri!.Host;
                hosts.Add(host);
                if (host == "api.groq.com")
                    return Task.FromResult(new HttpResponseMessage(HttpStatusCode.TooManyRequests)
                    {
                        Content = new StringContent("GROQ_RATE_LIMIT")
                    });

                var path = request.RequestUri!.AbsolutePath;
                if (hosts.Count(h => h == "generativelanguage.googleapis.com") == 1)
                {
                    return Task.FromResult(GeminiJson(new
                    {
                        outfits = new[]
                        {
                            new
                            {
                                itemIds = new[] { "a1", "q1", "g1" },
                                explanation = "Áo trắng phối quần đen và giày trắng gọn gàng.",
                                styleBadges = new[] { "Tông trung tính" }
                            }
                        }
                    }));
                }
                if (hosts.Count(h => h == "generativelanguage.googleapis.com") == 2)
                {
                    return Task.FromResult(GeminiJson(new
                    {
                        rules = new[]
                        {
                            new { mode = "require", category = "top", field = "colors", value = "white" }
                        },
                        softPreferences = "",
                        unresolved = Array.Empty<string>()
                    }));
                }

                return Task.FromResult(GeminiJson(new
                {
                    days = new[]
                    {
                        new { date = "2026-11-30", itemIds = new[] { "a1", "q1", "g1" }, explanation = "Ngày 1 gọn gàng.", styleBadges = new[] { "Tông trung tính" } },
                        new { date = "2026-12-01", itemIds = new[] { "a1", "q1", "g1" }, explanation = "Ngày 2 gọn gàng.", styleBadges = new[] { "Tông trung tính" } },
                        new { date = "2026-12-02", itemIds = new[] { "a1", "q1", "g1" }, explanation = "Ngày 3 gọn gàng.", styleBadges = new[] { "Tông trung tính" } }
                    }
                }));
            };

            using var client = app.CreateClient();

            using var suggestResp = await client.PostAsJsonAsync("/api/outfit-suggestions", Samples.Outfit());
            Expect(suggestResp.StatusCode == HttpStatusCode.OK, $"Expected 200 on suggest fallback, got {suggestResp.StatusCode}");

            var prefPayload = JsonSerializer.SerializeToNode(Samples.Outfit())!;
            prefPayload["preferences"] = "phải có áo trắng";
            using var prefResp = await client.PostAsJsonAsync("/api/outfit-suggestions/preferences", prefPayload);
            Expect(prefResp.StatusCode == HttpStatusCode.OK, $"Expected 200 on preferences fallback, got {prefResp.StatusCode}");

            var weeklyPayload = new
            {
                days = new[]
                {
                    new { date = "2026-11-30", occasion = "study" },
                    new { date = "2026-12-01", occasion = "work" },
                    new { date = "2026-12-02", occasion = "casual" }
                },
                items = JsonSerializer.SerializeToNode(Samples.Outfit())!["items"]
            };
            using var weeklyResp = await client.PostAsJsonAsync("/api/weekly-outfits", weeklyPayload);
            Expect(weeklyResp.StatusCode == HttpStatusCode.OK, $"Expected 200 on weekly fallback, got {weeklyResp.StatusCode}");

            Expect(hosts.Count(h => h == "api.groq.com") == 1 &&
                   hosts.Count(h => h == "generativelanguage.googleapis.com") == 4,
                $"Expected 1 Groq (then cooled down) + 4 Gemini calls, got {string.Join(",", hosts)}");
        }));

        tests.Add(("llm fallback: Groq 503 then Gemini 429 returns safe 429 without leaking raw body", async () =>
        {
            using var app = new ApiFactory();
            var calls = 0;
            app.Reply = (request, _) =>
            {
                calls++;
                if (request.RequestUri!.Host == "api.groq.com")
                    return Task.FromResult(new HttpResponseMessage(HttpStatusCode.ServiceUnavailable)
                    {
                        Content = new StringContent("RAW_GROQ_503")
                    });
                return Task.FromResult(new HttpResponseMessage(HttpStatusCode.TooManyRequests)
                {
                    Content = new StringContent("RAW_GEMINI_429")
                });
            };

            using var client = app.CreateClient();
            using var response = await client.PostAsJsonAsync("/api/outfit-suggestions", Samples.Outfit());
            var body = await response.Content.ReadAsStringAsync();
            Expect(response.StatusCode == HttpStatusCode.TooManyRequests, $"Expected 429, got {response.StatusCode}");
            Expect(calls == 2, $"Expected 2 provider calls, got {calls}");
            Expect(!body.Contains("RAW_GROQ_503") && !body.Contains("RAW_GEMINI_429"), "Raw provider error leaked");
        }));

        tests.Add(("llm fallback: malformed JSON from Groq falls back to Gemini and returns 502 only if all fail", async () =>
        {
            using var app = new ApiFactory();
            var calls = 0;
            app.Reply = (_, _) =>
            {
                calls++;
                return Task.FromResult(new HttpResponseMessage(HttpStatusCode.OK) { Content = new StringContent("not-json") });
            };

            using var client = app.CreateClient();
            using var response = await client.PostAsJsonAsync("/api/outfit-suggestions", Samples.Outfit());
            Expect(response.StatusCode == HttpStatusCode.BadGateway, $"Expected 502, got {response.StatusCode}");
            Expect(calls == 2, $"Expected fallback to Gemini when Groq returns malformed JSON (calls={calls})");
        }));

        tests.Add(("llm fallback: client cancellation stops immediately without calling Gemini", async () =>
        {
            using var app = new ApiFactory();
            var hosts = new List<string>();
            app.Reply = async (request, ct) =>
            {
                hosts.Add(request.RequestUri!.Host);
                await Task.Delay(Timeout.Infinite, ct);
                return new HttpResponseMessage(HttpStatusCode.OK);
            };

            using var client = app.CreateClient();
            using var cts = new CancellationTokenSource(TimeSpan.FromMilliseconds(100));
            try
            {
                using var response = await client.PostAsJsonAsync("/api/outfit-suggestions", Samples.Outfit(), cts.Token);
                Expect((int)response.StatusCode == 499, $"Expected 499, got {response.StatusCode}");
            }
            catch (OperationCanceledException) when (cts.IsCancellationRequested) { }

            Expect(hosts.Count == 1 && hosts[0] == "api.groq.com", $"Cancellation triggered fallback: {string.Join(",", hosts)}");
        }));

        tests.Add(("llm fallback: missing Groq key uses Gemini directly; missing both returns 503", async () =>
        {
            using var geminiOnlyApp = new ApiFactory { GroqKey = "" };
            var hosts = new List<string>();
            geminiOnlyApp.Reply = (request, _) =>
            {
                hosts.Add(request.RequestUri!.Host);
                return Task.FromResult(GeminiJson(new
                {
                    outfits = new[]
                    {
                        new { itemIds = new[] { "a1", "q1", "g1" }, explanation = "Bộ trắng đen từ Gemini.", styleBadges = new[] { "Tông trung tính" } }
                    }
                }));
            };
            using var client1 = geminiOnlyApp.CreateClient();
            using var resp1 = await client1.PostAsJsonAsync("/api/outfit-suggestions", Samples.Outfit());
            Expect(resp1.StatusCode == HttpStatusCode.OK && hosts.SequenceEqual(["generativelanguage.googleapis.com"]),
                $"Expected direct Gemini call, got {resp1.StatusCode} ({string.Join(",", hosts)})");

            using var noKeyApp = new ApiFactory { GroqKey = "", GeminiKey = "" };
            noKeyApp.Reply = (_, _) => throw new Exception("No-key request reached provider");
            using var client2 = noKeyApp.CreateClient();
            using var resp2 = await client2.PostAsJsonAsync("/api/outfit-suggestions", Samples.Outfit());
            Expect(resp2.StatusCode == HttpStatusCode.ServiceUnavailable, $"Expected 503 when both keys missing, got {resp2.StatusCode}");
        }));

        tests.Add(("clean architecture: ClosetMind.Application has zero AspNetCore or Infrastructure references", () =>
        {
            var appAssembly = typeof(FashionPlaybookStore).Assembly;
            var referenced = appAssembly.GetReferencedAssemblies().Select(a => a.Name ?? "").ToArray();
            Expect(!referenced.Any(n => n.StartsWith("ClosetMind.Infrastructure", StringComparison.OrdinalIgnoreCase)),
                "Application references Infrastructure");
            Expect(!referenced.Any(n => n.StartsWith("ClosetMind.Api", StringComparison.OrdinalIgnoreCase)),
                "Application references Api");
            Expect(!referenced.Any(n => n.StartsWith("Microsoft.AspNetCore", StringComparison.OrdinalIgnoreCase)),
                "Application references Microsoft.AspNetCore");
            return Task.CompletedTask;
        }));

        tests.Add(("llm key pool: rotates to second Groq key on 429 and skips cooled-down key next call", async () =>
        {
            using var app = new ApiFactory { GroqKey = "", GroqKeys = "groq-key-1, groq-key-2" };
            var usedAuthHeaders = new List<string>();
            app.Reply = (request, _) =>
            {
                var auth = request.Headers.Authorization?.Parameter ?? "";
                usedAuthHeaders.Add(auth);
                if (auth == "groq-key-1")
                    return Task.FromResult(new HttpResponseMessage(HttpStatusCode.TooManyRequests) { Content = new StringContent("429") });
                return Task.FromResult(Samples.GroqResult(["a1", "q1", "g1"]));
            };

            using var client = app.CreateClient();
            using var r1 = await client.PostAsJsonAsync("/api/outfit-suggestions", Samples.Outfit());
            Expect(r1.StatusCode == HttpStatusCode.OK, $"Expected 200 after rotating key, got {r1.StatusCode}");
            using var r2 = await client.PostAsJsonAsync("/api/outfit-suggestions", Samples.Outfit());
            Expect(r2.StatusCode == HttpStatusCode.OK, $"Expected 200 on second call, got {r2.StatusCode}");
            Expect(usedAuthHeaders.Contains("groq-key-1") && usedAuthHeaders.Count(h => h == "groq-key-2") == 2,
                $"Expected key-1 429 then key-2 used twice without retrying cooled key-1, got: {string.Join(",", usedAuthHeaders)}");
        }));

        tests.Add(("llm fallback: primary stall still reserves budget for Gemini fallback", async () =>
        {
            using var app = new ApiFactory { TimeoutSeconds = 6 };
            var hosts = new List<string>();
            app.Reply = async (request, ct) =>
            {
                hosts.Add(request.RequestUri!.Host);
                if (request.RequestUri.Host == "api.groq.com")
                {
                    await Task.Delay(Timeout.Infinite, ct);
                }
                return GeminiJson(new
                {
                    outfits = new[]
                    {
                        new { itemIds = new[] { "a1", "q1", "g1" }, explanation = "Áo trắng phối quần đen và giày trắng.", styleBadges = new[] { "Tông trung tính" } }
                    }
                });
            };

            using var client = app.CreateClient();
            using var resp = await client.PostAsJsonAsync("/api/outfit-suggestions", Samples.Outfit());
            Expect(resp.StatusCode == HttpStatusCode.OK, $"Expected 200 from Gemini fallback after Groq stall, got {resp.StatusCode}");
            Expect(hosts.SequenceEqual(["api.groq.com", "generativelanguage.googleapis.com"]),
                $"Expected Groq -> Gemini fallback, got {string.Join(",", hosts)}");
        }));

        tests.Add(("llm fallback: finish_reason length on Groq falls back to Gemini and OpenAiCompat works as 3rd provider", async () =>
        {
            using var app = new ApiFactory
            {
                OpenAiCompatEndpointUrl = "https://openrouter.example.com/api/v1/chat/completions",
                OpenAiCompatApiKey = "compat-key-1",
                OpenAiCompatModel = "qwen/qwen3-free"
            };
            var hosts = new List<string>();
            app.Reply = (request, _) =>
            {
                hosts.Add(request.RequestUri!.Host);
                if (request.RequestUri.Host == "api.groq.com")
                {
                    return Task.FromResult(new HttpResponseMessage(HttpStatusCode.OK)
                    {
                        Content = JsonContent.Create(new
                        {
                            choices = new[] { new { finish_reason = "length", message = new { content = "{\"outfits\":[" } } }
                        })
                    });
                }
                if (request.RequestUri.Host == "generativelanguage.googleapis.com")
                    return Task.FromResult(new HttpResponseMessage(HttpStatusCode.ServiceUnavailable));

                return Task.FromResult(new HttpResponseMessage(HttpStatusCode.OK)
                {
                    Content = JsonContent.Create(new
                    {
                        choices = new[]
                        {
                            new
                            {
                                finish_reason = "stop",
                                message = new
                                {
                                    content = JsonSerializer.Serialize(new
                                    {
                                        outfits = new[]
                                        {
                                            new { itemIds = new[] { "a1", "q1", "g1" }, explanation = "Áo trắng phối quần đen và giày trắng.", styleBadges = new[] { "Tông trung tính" } }
                                        }
                                    })
                                }
                            }
                        }
                    })
                });
            };

            using var client = app.CreateClient();
            using var resp = await client.PostAsJsonAsync("/api/outfit-suggestions", Samples.Outfit());
            Expect(resp.StatusCode == HttpStatusCode.OK, $"Expected 200 from OpenAiCompat 3rd fallback, got {resp.StatusCode}");
            Expect(hosts.Distinct().SequenceEqual(["api.groq.com", "generativelanguage.googleapis.com", "openrouter.example.com"]),
                $"Expected full 3-provider chain, got {string.Join(",", hosts)}");
        }));

        tests.Add(("llm groq payload: sends reasoning_effort for gpt-oss and omits for qwen", async () =>
        {
            using var gptOssApp = new ApiFactory { GroqModel = "openai/gpt-oss-120b" };
            string? gptOssBody = null;
            gptOssApp.Reply = async (req, ct) =>
            {
                gptOssBody = await req.Content!.ReadAsStringAsync(ct);
                return Samples.GroqResult(["a1", "q1", "g1"]);
            };
            using var c1 = gptOssApp.CreateClient();
            using var r1 = await c1.PostAsJsonAsync("/api/outfit-suggestions", Samples.Outfit());
            Expect(r1.StatusCode == HttpStatusCode.OK && gptOssBody is not null &&
                   gptOssBody.Contains("\"reasoning_effort\"", StringComparison.Ordinal),
                "Expected reasoning_effort for openai/gpt-oss-120b");

            using var qwenApp = new ApiFactory { GroqModel = "qwen/qwen3.8-27b" };
            string? qwenBody = null;
            qwenApp.Reply = async (req, ct) =>
            {
                qwenBody = await req.Content!.ReadAsStringAsync(ct);
                return Samples.GroqResult(["a1", "q1", "g1"]);
            };
            using var c2 = qwenApp.CreateClient();
            using var r2 = await c2.PostAsJsonAsync("/api/outfit-suggestions", Samples.Outfit());
            Expect(r2.StatusCode == HttpStatusCode.OK && qwenBody is not null &&
                   !qwenBody.Contains("\"reasoning_effort\"", StringComparison.Ordinal),
                "Expected reasoning_effort omitted for qwen/qwen3.8-27b");
        }));

        tests.Add(("llm gemini intra-fallback: 503 on primary model falls back to FastModel with LOW thinking", async () =>
        {
            using var app = new ApiFactory { GroqKey = "" };
            var paths = new List<string>();
            string? fastBody = null;
            app.Reply = async (req, ct) =>
            {
                paths.Add(req.RequestUri!.AbsolutePath);
                if (req.RequestUri.AbsolutePath.Contains("gemini-3-flash-preview", StringComparison.Ordinal))
                    return new HttpResponseMessage(HttpStatusCode.ServiceUnavailable);

                fastBody = await req.Content!.ReadAsStringAsync(ct);
                return GeminiJson(new
                {
                    outfits = new[]
                    {
                        new { itemIds = new[] { "a1", "q1", "g1" }, explanation = "Áo trắng phối quần đen và giày trắng.", styleBadges = new[] { "Tông trung tính" } }
                    }
                });
            };

            using var client = app.CreateClient();
            using var resp = await client.PostAsJsonAsync("/api/outfit-suggestions", Samples.Outfit());
            Expect(resp.StatusCode == HttpStatusCode.OK, $"Expected 200 after intra-provider fallback, got {resp.StatusCode}");
            Expect(paths.Count == 2 &&
                   paths[0].Contains("gemini-3-flash-preview", StringComparison.Ordinal) &&
                   paths[1].Contains("gemini-3.5-flash-lite", StringComparison.Ordinal),
                $"Expected primary -> fast fallback, got: {string.Join(",", paths)}");
            Expect(fastBody is not null && fastBody.Contains("\"thinkingLevel\":\"LOW\"", StringComparison.Ordinal),
                "Expected LOW thinking level clamped on flash-lite");
        }));

        tests.Add(("destination search: 429 on google_search does not cool down main gemini chat key pool", async () =>
        {
            using var app = new ApiFactory { GroqKey = "" };
            var d1 = DateOnly.FromDateTime(DateTime.UtcNow.AddDays(1)).ToString("yyyy-MM-dd");
            var d2 = DateOnly.FromDateTime(DateTime.UtcNow.AddDays(2)).ToString("yyyy-MM-dd");
            var d3 = DateOnly.FromDateTime(DateTime.UtcNow.AddDays(3)).ToString("yyyy-MM-dd");

            app.Reply = async (req, ct) =>
            {
                var uri = req.RequestUri!;
                if (uri.Host.Contains("geocoding-api.open-meteo.com", StringComparison.OrdinalIgnoreCase))
                {
                    return new HttpResponseMessage(HttpStatusCode.OK)
                    {
                        Content = JsonContent.Create(new { results = new[] { new { name = "Đà Lạt", country = "Việt Nam", latitude = 11.94, longitude = 108.45 } } })
                    };
                }
                if (uri.Host.Contains("api.open-meteo.com", StringComparison.OrdinalIgnoreCase))
                {
                    return new HttpResponseMessage(HttpStatusCode.OK)
                    {
                        Content = JsonContent.Create(new
                        {
                            daily = new
                            {
                                time = new[] { d1, d2, d3 },
                                weather_code = new[] { 2, 2, 3 },
                                temperature_2m_max = new[] { 22.0, 22.0, 21.0 },
                                temperature_2m_min = new[] { 14.0, 14.0, 13.0 },
                                precipitation_probability_max = new[] { 10, 10, 20 }
                            }
                        })
                    };
                }

                var reqBody = req.Content is null ? "" : await req.Content.ReadAsStringAsync(ct);
                if (reqBody.Contains("google_search", StringComparison.Ordinal))
                {
                    return new HttpResponseMessage(HttpStatusCode.TooManyRequests) { Content = new StringContent("SEARCH_429") };
                }

                if (!reqBody.Contains("itemIds", StringComparison.Ordinal))
                {
                    return GeminiJson(new
                    {
                        vibeSummary = "Đà Lạt se lạnh dịu nhẹ.",
                        dressEtiquette = "Mang áo khoác nhẹ.",
                        suggestedConcepts = new[] { "Phối lớp" },
                        climateNuance = "Ngày mát tối se lạnh.",
                        terrainAndFootwear = "Đường dốc nên mang sneaker.",
                        culturalDressCode = (string?)null,
                        photoPalette = new[] { "be", "nâu" },
                        essentialHints = new[] { "Áo khoác mỏng" }
                    });
                }

                return GeminiJson(new
                {
                    days = new[]
                    {
                        new { date = d1, itemIds = new[] { "a1", "q1", "g1" }, explanation = "Áo trắng phối quần đen và giày trắng.", styleBadges = new[] { "Tối giản" } },
                        new { date = d2, itemIds = new[] { "a2", "q1", "g1" }, explanation = "Áo be phối quần đen và giày trắng.", styleBadges = new[] { "Nhẹ nhàng" } },
                        new { date = d3, itemIds = new[] { "a1", "q2", "g1" }, explanation = "Áo trắng phối quần xanh và giày trắng.", styleBadges = new[] { "Tối giản" } }
                    },
                    missingItemHints = Array.Empty<string>()
                });
            };

            var payload = new
            {
                destination = "Đà Lạt",
                concepts = new[] { "Phối lớp" },
                days = new[]
                {
                    new { date = d1, occasion = "casual" },
                    new { date = d2, occasion = "study" },
                    new { date = d3, occasion = "work" }
                },
                items = JsonSerializer.SerializeToNode(Samples.OutfitWithOptions())!["items"]
            };

            using var client = app.CreateClient();
            using var resp = await client.PostAsJsonAsync("/api/stylist-agent/travel-pack", payload);
            Expect(resp.StatusCode == HttpStatusCode.OK, $"Expected 200 even when google_search 429s on single key, got {resp.StatusCode}: {await resp.Content.ReadAsStringAsync()}");
        }));
    }

    private static HttpResponseMessage GeminiJson(object content) => new(HttpStatusCode.OK)
    {
        Content = JsonContent.Create(new
        {
            candidates = new[]
            {
                new
                {
                    finishReason = "STOP",
                    content = new
                    {
                        parts = new[] { new { text = JsonSerializer.Serialize(content) } }
                    }
                }
            }
        })
    };

    private static void Expect(bool condition, string message)
    {
        if (!condition) throw new Exception(message);
    }
}
