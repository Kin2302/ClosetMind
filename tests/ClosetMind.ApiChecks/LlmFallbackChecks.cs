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

            Expect(hosts.Count(h => h == "api.groq.com") == 3 &&
                   hosts.Count(h => h == "generativelanguage.googleapis.com") == 3,
                $"Expected 3 Groq + 3 Gemini calls, got {string.Join(",", hosts)}");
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

        tests.Add(("llm fallback: malformed JSON from Groq returns 502 immediately without falling back", async () =>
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
            Expect(calls == 1, $"Malformed JSON triggered fallback (calls={calls})");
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
