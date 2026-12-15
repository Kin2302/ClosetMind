using System.Net;
using System.Net.Http.Json;
using System.Security.Cryptography;
using System.Text.Json;
using System.Text.Json.Nodes;
using Microsoft.IdentityModel.JsonWebTokens;
using Microsoft.IdentityModel.Tokens;

internal static class M2bChecks
{
    public static void Add(List<(string Name, Func<Task> Run)> tests)
    {
        tests.Add(("m2b weekly generates 3-day plan with Open-Meteo weather, 4-metric forwarding, and caches nearby requests", async () =>
        {
            using var app = new ApiFactory();
            var weatherCalls = 0;
            var pythonCalls = 0;
            JsonElement? capturedPython = null;
            app.Reply = async (message, ct) =>
            {
                if (message.RequestUri!.Host == "api.open-meteo.com")
                {
                    weatherCalls++;
                    return OpenMeteoResult();
                }
                if (message.RequestUri.AbsolutePath == "/ai/recommend")
                {
                    pythonCalls++;
                    capturedPython = await message.Content!.ReadFromJsonAsync<JsonElement>(ct);
                    return Samples.FashionAiRecommendJson("weekly_no_repeat", days:
                    [
                        (0, "2026-11-23", "work", ["a1", "q1", "g1"]),
                        (1, "2026-11-24", "study", ["a2", "q2", "g1", "c1"]),
                        (2, "2026-11-25", "casual", ["a3", "q3", "g1"])
                    ]);
                }
                return await Samples.DefaultPipelineReply(message, ct);
            };

            using var client = app.CreateClient();
            var req1 = WeeklyRequest(withLocation: true);
            using var res1 = await client.PostAsJsonAsync("/api/weekly-outfits", req1);
            Expect(res1.StatusCode == HttpStatusCode.OK, $"Expected 200, got {res1.StatusCode}: {await res1.Content.ReadAsStringAsync()}");
            var body1 = await res1.Content.ReadFromJsonAsync<JsonElement>();
            Expect(body1.GetProperty("status").GetString() == "ok" && body1.GetProperty("notice").ValueKind == JsonValueKind.Null, "Unexpected notice on clean plan");
            Expect(body1.GetProperty("understood").GetArrayLength() >= 1, "Missing understood chips");
            var outDays = body1.GetProperty("days");
            Expect(outDays.GetArrayLength() == 3, "Expected 3 days in response");
            Expect(outDays[0].GetProperty("weather").GetProperty("conditionVi").GetString() == "Trời quang", "Wrong WMO mapping for day 1");
            Expect(outDays[1].GetProperty("weather").GetProperty("conditionCode").GetString() == "rain", "Wrong WMO mapping for day 2");
            Expect(!outDays[0].GetProperty("hasAdjacentRepeat").GetBoolean() &&
                   !outDays[1].GetProperty("hasAdjacentRepeat").GetBoolean() &&
                   !outDays[2].GetProperty("hasAdjacentRepeat").GetBoolean(), "Shoes reuse was wrongly flagged as primary repeat");

            var pyDay2Weather = capturedPython!.Value.GetProperty("days")[1].GetProperty("weather");
            Expect(pyDay2Weather.GetProperty("rainProb").GetInt32() == 85 &&
                   pyDay2Weather.GetProperty("uvMax").GetDouble() == 6.5, "4-metric weather did not reach Python AI");

            // Nearby coordinates round to the same 0.01° key and must hit IMemoryCache.
            var req2 = WeeklyRequest(withLocation: true);
            req2["location"]!["latitude"] = 10.774;
            req2["location"]!["longitude"] = 106.701;
            using var res2 = await client.PostAsJsonAsync("/api/weekly-outfits", req2);
            Expect(res2.StatusCode == HttpStatusCode.OK, "Cached weather request failed");
            Expect(weatherCalls == 1 && pythonCalls == 2, $"Weather cache missed (weatherCalls={weatherCalls}, pythonCalls={pythonCalls})");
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
                    return await Samples.DefaultPipelineReply(message, ct);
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

        tests.Add(("m2b weekly flags unavoidable adjacent repeat with transparent notice on small wardrobe", async () =>
        {
            using var app = new ApiFactory();
            app.Reply = async (req, ct) =>
            {
                if (req.RequestUri!.AbsolutePath == "/ai/recommend")
                {
                    return Samples.FashionAiRecommendJson("weekly_no_repeat", days:
                    [
                        (0, "2026-11-23", "work", ["a1", "q1"]),
                        (1, "2026-11-24", "study", ["a1", "q1"]),
                        (2, "2026-11-25", "casual", ["a1", "q1"])
                    ]);
                }
                return await Samples.DefaultPipelineReply(req, ct);
            };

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
                   days[2].GetProperty("hasAdjacentRepeat").GetBoolean(), "Adjacent repeat flag missing");
            Expect(body.GetProperty("notice").GetString()!.Contains("dùng lại món chính"), "Missing repeat notice");
        }));

        tests.Add(("m2b swap-day sends lockedDays, swapDayIndex, excludedOutfits, and attaches weather", async () =>
        {
            using var app = new ApiFactory();
            JsonElement? capturedPython = null;
            app.Reply = async (message, ct) =>
            {
                if (message.RequestUri!.Host == "api.open-meteo.com")
                    return OpenMeteoResult();
                if (message.RequestUri.AbsolutePath == "/ai/recommend")
                {
                    capturedPython = await message.Content!.ReadFromJsonAsync<JsonElement>(ct);
                    return Samples.FashionAiRecommendJson("weekly_no_repeat", days:
                    [
                        (0, "Ngày trước", "study", ["a2", "q2", "g1"]),
                        (1, "2026-11-24", "study", ["a3", "q3", "g1"])
                    ]);
                }
                return await Samples.DefaultPipelineReply(message, ct);
            };

            using var client = app.CreateClient();
            using var response = await client.PostAsJsonAsync("/api/weekly-outfits/swap-day", SwapRequest());
            Expect(response.StatusCode == HttpStatusCode.OK, $"Swap failed: {await response.Content.ReadAsStringAsync()}");
            var body = await response.Content.ReadFromJsonAsync<JsonElement>();
            Expect(body.GetProperty("status").GetString() == "ok", "Unexpected swap status");
            Expect(body.GetProperty("day").GetProperty("itemIds")[0].GetString() == "a3", "Wrong swapped outfit");
            Expect(body.GetProperty("day").GetProperty("weather").GetProperty("conditionCode").GetString() == "rain", "Missing weather on swapped day");
            Expect(!body.GetProperty("day").GetProperty("hasAdjacentRepeat").GetBoolean(), "Non-adjacent swap flagged as repeat");

            var goal = capturedPython!.Value.GetProperty("planningGoal");
            Expect(goal.GetProperty("swapDayIndex").GetInt32() == 1, "Wrong swapDayIndex");
            Expect(goal.GetProperty("lockedDays").GetProperty("0")[0].GetString() == "a2", "Missing locked previous day");
            Expect(goal.GetProperty("excludedOutfits")[0][0].GetString() == "a1", "Current outfit not excluded");
        }));

        tests.Add(("m2b swap-day handles exhausted without calling explanation LLM", async () =>
        {
            using var app = new ApiFactory();
            var explanationCalled = false;
            app.Reply = async (req, ct) =>
            {
                if (req.RequestUri!.Host == "api.open-meteo.com")
                    return OpenMeteoResult();
                if (req.RequestUri.AbsolutePath == "/ai/recommend")
                    return Samples.FashionAiRecommendJson("weekly_no_repeat", status: "exhausted", days: [], notice: "Đã hết bộ mới.");
                if (req.RequestUri.Host == "api.groq.com")
                {
                    var raw = await req.Content!.ReadAsStringAsync(ct);
                    if (raw.Contains("fashion_outfit_explanations", StringComparison.Ordinal))
                        explanationCalled = true;
                    return await Samples.DefaultPipelineReply(
                        new HttpRequestMessage(HttpMethod.Post, req.RequestUri) { Content = new StringContent(raw, System.Text.Encoding.UTF8, "application/json") },
                        ct);
                }
                return await Samples.DefaultPipelineReply(req, ct);
            };

            using var client = app.CreateClient();
            using var noMore = await client.PostAsJsonAsync("/api/weekly-outfits/swap-day", SwapRequest());
            Expect(noMore.StatusCode == HttpStatusCode.OK, "exhausted swap failed");
            var body = await noMore.Content.ReadFromJsonAsync<JsonElement>();
            Expect(body.GetProperty("status").GetString() == "exhausted" &&
                   body.GetProperty("day").ValueKind == JsonValueKind.Null, "Expected null day for exhausted");
            Expect(!explanationCalled, "Exhausted swap called explanation LLM unnecessarily");
        }));

        foreach (var invalid in new[] { "too-few-days", "too-many-days", "non-ascending-dates", "span-over-14-days", "duplicate-item-id" })
        {
            tests.Add(($"m2b weekly rejects invalid input before providers: {invalid}", async () =>
            {
                using var app = new ApiFactory();
                app.Reply = (_, _) => throw new Exception("Invalid weekly request reached provider");
                var req = WeeklyRequest(withLocation: false);
                if (invalid == "too-few-days")
                    req["days"] = JsonSerializer.SerializeToNode(new[] { new { date = "2026-11-23", occasion = "work" }, new { date = "2026-11-24", occasion = "study" } });
                else if (invalid == "too-many-days")
                    req["days"] = JsonSerializer.SerializeToNode(Enumerable.Range(0, 8).Select(i => new { date = $"2026-11-{20 + i:00}", occasion = "work" }).ToArray());
                else if (invalid == "non-ascending-dates")
                    req["days"] = JsonSerializer.SerializeToNode(new[] { new { date = "2026-11-24", occasion = "work" }, new { date = "2026-11-23", occasion = "study" }, new { date = "2026-11-25", occasion = "casual" } });
                else if (invalid == "span-over-14-days")
                    req["days"] = JsonSerializer.SerializeToNode(new[] { new { date = "2026-11-01", occasion = "work" }, new { date = "2026-11-02", occasion = "study" }, new { date = "2026-11-15", occasion = "casual" } });
                else if (invalid == "duplicate-item-id")
                    ((JsonArray)req["items"]!).Add(JsonSerializer.SerializeToNode(new { itemId = "a1", name = "Trùng", category = "top", colors = new[] { "white" } }));

                using var client = app.CreateClient();
                using var response = await client.PostAsJsonAsync("/api/weekly-outfits", req);
                Expect(response.StatusCode == HttpStatusCode.BadRequest, $"Expected 400 for {invalid}, got {response.StatusCode}");
            }));
        }

        tests.Add(("m2b weekly and swap-day enforce auth, incomplete wardrobe 422, invented ID 502, and safe Groq 502/429 errors", async () =>
        {
            using var rsa = RSA.Create(2048);
            var key = new RsaSecurityKey(rsa) { KeyId = "k1" };
            using var authApp = new ApiFactory { RequireAuth = true, SigningKey = key };
            authApp.Reply = (_, _) => throw new Exception("Unauthenticated request reached provider");
            using var unauthClient = authApp.CreateClient();
            using var unauthWeekly = await unauthClient.PostAsJsonAsync("/api/weekly-outfits", WeeklyRequest(false));
            using var unauthSwap = await unauthClient.PostAsJsonAsync("/api/weekly-outfits/swap-day", SwapRequest());
            Expect(unauthWeekly.StatusCode == HttpStatusCode.Unauthorized && unauthSwap.StatusCode == HttpStatusCode.Unauthorized, "Weekly endpoints bypassed JWT auth");

            using var app = new ApiFactory { GeminiKey = "" };
            app.Reply = (_, _) => Task.FromResult(new HttpResponseMessage(HttpStatusCode.TooManyRequests) { Content = new StringContent("SECRET_LIMIT_KEY") });
            using var client = app.CreateClient();

            var tiny = WeeklyRequest(false);
            tiny["items"] = JsonSerializer.SerializeToNode(new[] { new { itemId = "a1", name = "Áo", category = "top", colors = new[] { "white" } } });
            using var tinyRes = await client.PostAsJsonAsync("/api/weekly-outfits", tiny);
            Expect(tinyRes.StatusCode == HttpStatusCode.UnprocessableEntity, $"Expected 422 for incomplete wardrobe, got {tinyRes.StatusCode}");

            using var rateRes = await client.PostAsJsonAsync("/api/weekly-outfits", WeeklyRequest(false));
            var rateText = await rateRes.Content.ReadAsStringAsync();
            Expect(rateRes.StatusCode == HttpStatusCode.TooManyRequests && !rateText.Contains("SECRET_LIMIT_KEY"), "429 leaked raw provider message");

            using var badApp = new ApiFactory();
            badApp.Reply = async (req, ct) =>
            {
                if (req.RequestUri!.AbsolutePath == "/ai/recommend")
                {
                    return Samples.FashionAiRecommendJson("weekly_no_repeat", days:
                    [
                        (0, "2026-11-23", "work", ["invented-id", "q1"]),
                        (1, "2026-11-24", "study", ["a2", "q2"]),
                        (2, "2026-11-25", "casual", ["a3", "q3"])
                    ]);
                }
                return await Samples.DefaultPipelineReply(req, ct);
            };
            using var badClient = badApp.CreateClient();
            using var badRes = await badClient.PostAsJsonAsync("/api/weekly-outfits", WeeklyRequest(false));
            Expect(badRes.StatusCode == HttpStatusCode.BadGateway, $"Expected 502 for invented ID from Python AI, got {badRes.StatusCode}");
        }));

        tests.Add(("m2b weekly falls back to MET Norway when Open-Meteo returns 429", async () =>
        {
            using var app = new ApiFactory();
            var weatherHosts = new List<string>();
            app.Reply = async (message, ct) =>
            {
                if (message.RequestUri!.Host == "api.open-meteo.com")
                {
                    weatherHosts.Add(message.RequestUri.Host);
                    return new HttpResponseMessage(HttpStatusCode.TooManyRequests) { Content = new StringContent("rate_limited") };
                }
                if (message.RequestUri.Host == "api.met.no")
                {
                    weatherHosts.Add(message.RequestUri.Host);
                    return MetNoResult();
                }
                return await Samples.DefaultPipelineReply(message, ct);
            };

            using var client = app.CreateClient();
            using var response = await client.PostAsJsonAsync("/api/weekly-outfits", WeeklyRequest(withLocation: true));
            Expect(response.StatusCode == HttpStatusCode.OK, $"Expected 200 via MET Norway fallback, got {response.StatusCode}");
            Expect(weatherHosts.SequenceEqual(["api.open-meteo.com", "api.met.no"]), $"Wrong weather fallback chain: {string.Join(",", weatherHosts)}");
            var body = await response.Content.ReadFromJsonAsync<JsonElement>();
            Expect(body.GetProperty("days")[1].GetProperty("weather").GetProperty("conditionCode").GetString() == "rain", "MET Norway rain mapping failed");
        }));

        tests.Add(("m2b weekly forwards day anchorItemIds as pinnedItemIds and batches explanations into 1 LLM call", async () =>
        {
            using var app = new ApiFactory();
            var explanationCalls = 0;
            JsonElement? capturedPython = null;
            app.Reply = async (req, ct) =>
            {
                if (req.RequestUri!.AbsolutePath == "/ai/recommend")
                {
                    var rawPy = await req.Content!.ReadAsStringAsync(ct);
                    capturedPython = JsonDocument.Parse(rawPy).RootElement;
                    return await Samples.DefaultPipelineReply(
                        new HttpRequestMessage(HttpMethod.Post, req.RequestUri) { Content = new StringContent(rawPy, System.Text.Encoding.UTF8, "application/json") },
                        ct);
                }
                if (req.RequestUri.Host == "api.groq.com")
                {
                    var raw = await req.Content!.ReadAsStringAsync(ct);
                    if (raw.Contains("fashion_outfit_explanations", StringComparison.Ordinal))
                        explanationCalls++;
                    return await Samples.DefaultPipelineReply(
                        new HttpRequestMessage(HttpMethod.Post, req.RequestUri) { Content = new StringContent(raw, System.Text.Encoding.UTF8, "application/json") },
                        ct);
                }
                return await Samples.DefaultPipelineReply(req, ct);
            };

            var req = WeeklyRequest(withLocation: false);
            req["days"]![0]!["anchorItemIds"] = JsonSerializer.SerializeToNode(new[] { "a1" });
            using var client = app.CreateClient();
            using var resp = await client.PostAsJsonAsync("/api/weekly-outfits", req);
            Expect(resp.StatusCode == HttpStatusCode.OK, $"Expected 200, got {resp.StatusCode}");
            Expect(explanationCalls == 1, $"Expected 1 batched explanation call, got {explanationCalls}");
            Expect(capturedPython!.Value.GetProperty("days")[0].GetProperty("pinnedItemIds")[0].GetString() == "a1", "Day 0 anchorItemIds not forwarded as pinnedItemIds");
        }));
    }

    private static HttpResponseMessage MetNoResult() => new(HttpStatusCode.OK)
    {
        Content = JsonContent.Create(new
        {
            properties = new
            {
                timeseries = new object[]
                {
                    new { time = "2026-11-23T06:00:00Z", data = new { instant = new { details = new { air_temperature = 31.2 } }, next_12_hours = new { summary = new { symbol_code = "clearsky_day" } } } },
                    new { time = "2026-11-24T06:00:00Z", data = new { instant = new { details = new { air_temperature = 26.4 } }, next_12_hours = new { summary = new { symbol_code = "rain_day" } } } },
                    new { time = "2026-11-25T06:00:00Z", data = new { instant = new { details = new { air_temperature = 28.0 } }, next_12_hours = new { summary = new { symbol_code = "cloudy" } } } }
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
                precipitation_probability_max = new[] { 10, 85, 25 },
                uv_index_max = new[] { 8.0, 6.5, 7.0 }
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
