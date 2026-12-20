using System.Net;
using System.Net.Http.Json;
using System.Text.Json;
using System.Text.Json.Nodes;
using Microsoft.AspNetCore.Authentication.JwtBearer;
using Microsoft.AspNetCore.Hosting;
using Microsoft.AspNetCore.Mvc.Testing;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.IdentityModel.Protocols.OpenIdConnect;
using Microsoft.IdentityModel.Tokens;

if (args.Contains("--eval-live", StringComparer.OrdinalIgnoreCase))
    return await AiQualityEvalRunner.RunAsync(args);

var tests = new List<(string Name, Func<Task> Run)>
{
    ("suggestion returns real item IDs without requiring login", async () =>
    {
        using var app = new ApiFactory();
        using var client = app.CreateClient();
        using var response = await client.PostAsJsonAsync("/api/outfit-suggestions", Samples.Outfit());
        Check(response.StatusCode == HttpStatusCode.OK, $"Expected 200, got {response.StatusCode}: {await response.Content.ReadAsStringAsync()}");
        var body = await response.Content.ReadFromJsonAsync<JsonElement>();
        Check(body.GetProperty("status").GetString() == "ok", "Expected successful suggestion status");
        var outfits = body.GetProperty("outfits");
        Check(outfits.GetArrayLength() == 1, "Expected one available outfit");
        Check(outfits[0].GetProperty("itemIds").EnumerateArray().Select(x => x.GetString()).SequenceEqual(["a1", "q1", "g1"]), "Unexpected selected items");
        Check(!string.IsNullOrWhiteSpace(outfits[0].GetProperty("explanation").GetString()), "Missing explanation");
    }),
    ("suggestion rejects invented IDs instead of returning them to the app", async () =>
    {
        using var app = new ApiFactory();
        app.Reply = (_, _) => Task.FromResult(Samples.GroqResult(["invented", "q1", "g1"]));
        using var client = app.CreateClient();
        var req = JsonSerializer.SerializeToNode(Samples.Outfit())!;
        req["preferences"] = "ưu tiên gọn gàng";
        using var response = await client.PostAsJsonAsync("/api/outfit-suggestions", req);
        Check(response.StatusCode == HttpStatusCode.BadGateway, "Invented item was accepted");
    }),
    ("try-on returns the generated image for one person and one garment", async () =>
    {
        using var app = new ApiFactory();
        app.Reply = Samples.FashnReply;
        using var client = app.CreateClient();
        using var form = Samples.TryOn();
        using var response = await client.PostAsync("/api/try-on", form);
        Check(response.StatusCode == HttpStatusCode.OK, $"Expected image, got {response.StatusCode}: {await response.Content.ReadAsStringAsync()}");
        Check(response.Content.Headers.ContentType?.MediaType == "image/png", "Wrong image type");
        Check((await response.Content.ReadAsByteArrayAsync()).SequenceEqual(Samples.Png), "Returned image is not the provider result");
    })
};

tests.Add(("suggestion forwards excludedOutfits to Python AI and returns new outfit", async () =>
{
    using var app = new ApiFactory();
    JsonElement? capturedPython = null;
    app.Reply = async (message, ct) =>
    {
        if (message.RequestUri!.AbsolutePath == "/ai/recommend")
        {
            var raw = await message.Content!.ReadAsStringAsync(ct);
            capturedPython = JsonDocument.Parse(raw).RootElement;
            return Samples.FashionAiRecommendJson("single_top3", singleOutfits: [["a2", "q1", "g1"]]);
        }
        return await Samples.DefaultPipelineReply(message, ct);
    };
    var request = Samples.OutfitWithOptions();
    request["excludedOutfits"] = JsonSerializer.SerializeToNode(new[] { new[] { "g1", "a1", "q1" } });
    using var client = app.CreateClient();
    using var response = await client.PostAsJsonAsync("/api/outfit-suggestions", request);
    Check(response.StatusCode == HttpStatusCode.OK, $"Expected new outfit: {await response.Content.ReadAsStringAsync()}");
    var result = await response.Content.ReadFromJsonAsync<JsonElement>();
    var outfits = result.GetProperty("outfits");
    Check(result.GetProperty("status").GetString() == "ok" && outfits.GetArrayLength() == 1, "Expected 1 new outfit");
    Check(outfits[0].GetProperty("itemIds")[0].GetString() == "a2", "Wrong itemIds returned");
    Check(capturedPython!.Value.GetProperty("planningGoal").GetProperty("excludedOutfits")[0][0].GetString() == "g1", "History did not reach Python AI");
}
));

tests.Add(("suggestion stops at session limit of 30 excluded outfits without calling providers", async () =>
{
    using var app = new ApiFactory { GroqKey = "", GeminiKey = "" };
    app.Reply = (_, _) => throw new Exception("Session limit 30 reached provider");
    using var client = app.CreateClient();
    using var response = await client.PostAsJsonAsync("/api/outfit-suggestions", Samples.OutfitWithHistory(30));
    Check(response.StatusCode == HttpStatusCode.OK, $"Unexpected limit response: {await response.Content.ReadAsStringAsync()}");
    var body = await response.Content.ReadFromJsonAsync<JsonElement>();
    Check(body.GetProperty("status").GetString() == "session_limit_reached", "Wrong session status");
    Check(body.GetProperty("outfits").GetArrayLength() == 0, "Expected 0 outfits at session limit");
}
));

tests.Add(("suggestion rejects an excluded outfit with an invented item before calling providers", async () =>
{
    using var app = new ApiFactory();
    var calls = 0;
    app.Reply = (_, _) => { calls++; return Task.FromResult(Samples.GroqResult(["a1", "q1", "g1"])); };
    var request = JsonSerializer.SerializeToNode(Samples.Outfit())!;
    request["excludedOutfits"] = JsonSerializer.SerializeToNode(new[] { new[] { "invented", "q1", "g1" } });
    using var client = app.CreateClient();
    using var response = await client.PostAsJsonAsync("/api/outfit-suggestions", request);
    Check(response.StatusCode == HttpStatusCode.BadRequest, "Invented history ID was accepted");
    Check(calls == 0, "Invalid history reached provider");
}
));

foreach (var (name, json) in new[]
{
    ("null history", "null"),
    ("object history", "{}"),
    ("numeric history", "42"),
    ("null selection", "[null]"),
    ("string selection", "[\"a1\"]"),
    ("empty selection", "[[]]"),
    ("accessory in exclusion", "[[\"d1\",\"p1\"]]"),
    ("unknown ID category", "[[\"u1\",\"g1\"]]"),
    ("duplicate ID", "[[\"a1\",\"a1\",\"g1\"]]"),
    ("duplicate set", "[[\"a1\",\"q1\",\"g1\"],[\"g1\",\"a1\",\"q1\"]]"),
    ("wrong case ID", "[[\"A1\",\"q1\",\"g1\"]]"),
    ("blank ID", "[[\"  \",\"g1\"]]"),
    ("null ID", "[[null,\"g1\"]]"),
    ("numeric ID", "[[42,\"g1\"]]"),
    ("long ID", JsonSerializer.Serialize(new[] { new[] { new string('a', 129), "g1" } })),
    ("over 30 sets", Samples.OutfitWithHistory(31)["excludedOutfits"]!.ToJsonString())
})
{
    tests.Add(($"suggestion validates exclusion input: {name}", async () =>
    {
        using var app = new ApiFactory();
        var calls = 0;
        app.Reply = (_, _) => { calls++; return Task.FromResult(Samples.GroqResult(["a2", "q1", "g1"])); };
        var request = name == "over 30 sets" ? Samples.OutfitWithHistory(31) : Samples.OutfitWithOptions();
        request["excludedOutfits"] = JsonNode.Parse(json);
        using var client = app.CreateClient();
        using var response = await client.PostAsJsonAsync("/api/outfit-suggestions", request);
        Check(response.StatusCode == HttpStatusCode.BadRequest, $"Expected 400: {await response.Content.ReadAsStringAsync()}");
        Check(response.Content.Headers.ContentType?.MediaType == "application/problem+json", "Expected validation ProblemDetails");
        Check(calls == 0, "Invalid exclusion input reached provider");
    }
    ));
}

foreach (var ids in new[] { new[] { "d1" }, new[] { "d1", "g1" }, new[] { "a1", "s1", "g1" } })
{
    tests.Add(($"suggestion accepts valid exclusion groups: {string.Join(',', ids)}", async () =>
    {
        using var app = new ApiFactory();
        var request = Samples.OutfitWithOptions();
        request["excludedOutfits"] = JsonSerializer.SerializeToNode(new[] { ids });
        using var client = app.CreateClient();
        using var response = await client.PostAsJsonAsync("/api/outfit-suggestions", request);
        Check(response.StatusCode == HttpStatusCode.OK, "Valid dress or skirt history was rejected");
        var body = await response.Content.ReadFromJsonAsync<JsonElement>();
        Check(body.GetProperty("status").GetString() == "ok" && body.GetProperty("outfits").GetArrayLength() == 1, "Expected 1 outfit");
    }
    ));
}

tests.Add(("suggestion accepts an explicit empty history for a new request", async () =>
{
    using var app = new ApiFactory();
    var request = JsonSerializer.SerializeToNode(Samples.Outfit())!;
    request["excludedOutfits"] = new JsonArray();
    using var client = app.CreateClient();
    using var response = await client.PostAsJsonAsync("/api/outfit-suggestions", request);
    Check(response.IsSuccessStatusCode, "Empty initial history was rejected");
    Check((await response.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("status").GetString() == "ok", "Wrong initial status");
}
));

tests.Add(("suggestion validates history before returning session limit", async () =>
{
    using var app = new ApiFactory { GroqKey = "", GeminiKey = "" };
    app.Reply = (_, _) => throw new Exception("Invalid capped request reached provider");
    var request = Samples.OutfitWithHistory(30);
    request["excludedOutfits"]![29]![0] = "invented";
    using var client = app.CreateClient();
    using var response = await client.PostAsJsonAsync("/api/outfit-suggestions", request);
    Check(response.StatusCode == HttpStatusCode.BadRequest, "Invalid history was accepted as a completed session");
}
));

foreach (var (failure, expected, expectedCalls) in new[]
{
    ("quota", 429, 2), ("forbidden", 503, 1), ("network", 502, 1), ("timeout", 504, 1),
    ("malformed JSON", 502, 1), ("malformed envelope", 502, 1), ("missing key", 503, 0)
})
{
    tests.Add(($"suggestion preserves provider errors with history: {failure}", async () =>
    {
        using var app = new ApiFactory
        {
            TimeoutSeconds = 1,
            GroqKey = failure == "missing key" ? "" : "fake-groq-key",
            GeminiKey = ""
        };
        var calls = 0;
        app.Reply = async (_, ct) =>
        {
            calls++;
            if (failure == "network") throw new HttpRequestException("RAW_PROVIDER_DETAILS");
            if (failure == "timeout") await Task.Delay(Timeout.Infinite, ct);
            return failure switch
            {
                "quota" => new(HttpStatusCode.TooManyRequests) { Content = new StringContent("RAW_PROVIDER_DETAILS") },
                "forbidden" => new(HttpStatusCode.Forbidden) { Content = new StringContent("RAW_PROVIDER_DETAILS") },
                "malformed JSON" => new(HttpStatusCode.OK) { Content = new StringContent("not JSON") },
                _ => new(HttpStatusCode.OK) { Content = JsonContent.Create(new { choices = Array.Empty<object>() }) }
            };
        };
        using var client = app.CreateClient();
        var req = Samples.OutfitWithHistory(1);
        req["preferences"] = "không mặc màu đỏ";
        using var response = await client.PostAsJsonAsync("/api/outfit-suggestions", req);
        Check((int)response.StatusCode == expected, $"Provider failure was mistaken for no new outfits (got {(int)response.StatusCode}, expected {expected})");
        Check(response.Content.Headers.ContentType?.MediaType == "application/problem+json", "Expected error ProblemDetails");
        Check(!(await response.Content.ReadAsStringAsync()).Contains("RAW_PROVIDER_DETAILS"), "Provider details leaked");
        Check(calls == expectedCalls, $"Provider failure triggered unexpected call count: {calls} != {expectedCalls}");
    }
    ));
}

tests.Add(("suggestion returns up to 3 outfits with batched 1-shot selection and explanations", async () =>
{
    using var app = new ApiFactory();
    var selectCalls = 0;
    app.Reply = async (req, ct) =>
    {
        if (req.RequestUri!.AbsolutePath == "/ai/recommend")
            return Samples.FashionAiRecommendJson("single_top3", singleOutfits: [["a1", "q1", "g1"], ["a2", "q1", "g1"], ["a3", "q1", "g1"]]);
        if (req.RequestUri.Host == "api.groq.com")
        {
            var raw = await req.Content!.ReadAsStringAsync(ct);
            if (raw.Contains("fashion_select_single", StringComparison.Ordinal))
                selectCalls++;
            return await Samples.DefaultPipelineReply(
                new HttpRequestMessage(HttpMethod.Post, req.RequestUri) { Content = new StringContent(raw, System.Text.Encoding.UTF8, "application/json") },
                ct);
        }
        return await Samples.DefaultPipelineReply(req, ct);
    };
    var request = JsonSerializer.SerializeToNode(Samples.Outfit())!;
    var items = (JsonArray)request["items"]!;
    foreach (var id in new[] { "a2", "a3" })
        items.Add(JsonSerializer.SerializeToNode(new { itemId = id, name = "Áo khác", category = "top" }));
    using var client = app.CreateClient();
    using var response = await client.PostAsJsonAsync("/api/outfit-suggestions", request);
    Check(response.StatusCode == HttpStatusCode.OK, "3 outfits failed");
    var outfits = (await response.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("outfits");
    Check(outfits.GetArrayLength() == 3, "Expected 3 outfits");
    Check(selectCalls == 1, $"Expected 1 batched selection+explanation call, got {selectCalls}");
}
));

tests.Add(("suggestion filters unknown and accessory items out before sending wardrobe to Python AI", async () =>
{
    using var app = new ApiFactory();
    JsonElement? capturedPython = null;
    app.Reply = async (req, ct) =>
    {
        if (req.RequestUri!.AbsolutePath == "/ai/recommend")
        {
            var raw = await req.Content!.ReadAsStringAsync(ct);
            capturedPython = JsonDocument.Parse(raw).RootElement;
            return Samples.FashionAiRecommendJson("single_top3");
        }
        return await Samples.DefaultPipelineReply(req, ct);
    };
    using var client = app.CreateClient();
    using var response = await client.PostAsJsonAsync("/api/outfit-suggestions", Samples.OutfitWithOptions());
    Check(response.IsSuccessStatusCode, "Suggest with options failed");
    var sentIds = capturedPython!.Value.GetProperty("wardrobe").EnumerateArray().Select(x => x.GetProperty("id").GetString()).ToArray();
    Check(sentIds.Contains("a1") && sentIds.Contains("d1") && !sentIds.Contains("u1") && !sentIds.Contains("p1"),
        "Unknown or accessory items were sent to Python AI");
}
));

foreach (var invalid in new[] { "occasion", "duplicate", "null-item", "unknown-category", "null-items", "invalid-color", "too-many-items" })
{
    tests.Add(($"suggestion rejects invalid input: {invalid}", async () =>
    {
        using var app = new ApiFactory();
        app.Reply = (_, _) => throw new Exception("Invalid input reached the provider");
        using var client = app.CreateClient();
        var body = JsonSerializer.SerializeToNode(Samples.Outfit())!;
        switch (invalid)
        {
            case "occasion": body["occasion"] = "party"; break;
            case "duplicate": body["items"]![1]!["itemId"] = "a1"; break;
            case "null-item": body["items"]![1] = null; break;
            case "unknown-category": body["items"]![1]!["category"] = "bottom"; break;
            case "null-items": body["items"] = null; break;
            case "invalid-color": body["items"]![0]!["colors"] = new JsonArray("invisible"); break;
            case "too-many-items": body["items"] = new JsonArray(Enumerable.Range(0, 201).Select(_ => body["items"]![0]!.DeepClone()).ToArray()); break;
        }
        using var response = await client.PostAsJsonAsync("/api/outfit-suggestions", body);
        Check(response.StatusCode == HttpStatusCode.BadRequest, $"Expected 400, got {response.StatusCode}");
    }
    ));
}

foreach (var bottomCategory in new[] { "pants", "skirt" })
{
    tests.Add(($"suggestion accepts two tops and one {bottomCategory} without shoes", async () =>
    {
        using var app = new ApiFactory();
        app.Reply = async (req, ct) =>
        {
            if (req.RequestUri!.AbsolutePath == "/ai/recommend")
                return Samples.FashionAiRecommendJson("single_top3", singleOutfits: [["a1", "q1"], ["a2", "q1"]]);
            return await Samples.DefaultPipelineReply(req, ct);
        };
        var request = JsonSerializer.SerializeToNode(new
        {
            occasion = "study",
            items = new[]
            {
                new { itemId = "a1", name = "Áo trắng", category = "top" },
                new { itemId = "a2", name = "Áo xanh", category = "top" },
                new { itemId = "q1", name = "Quần hoặc chân váy", category = bottomCategory }
            }
        })!;
        using var client = app.CreateClient();
        using var response = await client.PostAsJsonAsync("/api/outfit-suggestions", request);
        Check(response.StatusCode == HttpStatusCode.OK, $"Shirt and bottom were rejected: {await response.Content.ReadAsStringAsync()}");
        var body = await response.Content.ReadFromJsonAsync<JsonElement>();
        Check(body.GetProperty("outfits").GetArrayLength() == 2, "Expected both available shirt-bottom pairs");
    }));
}

tests.Add(("suggestion reports missing groups without contacting providers", async () =>
{
    using var app = new ApiFactory();
    app.Reply = (_, _) => throw new Exception("Incomplete wardrobe reached provider");
    using var client = app.CreateClient();
    var body = JsonSerializer.SerializeToNode(Samples.Outfit())!;
    ((JsonArray)body["items"]!).RemoveAt(1);
    using var response = await client.PostAsJsonAsync("/api/outfit-suggestions", body);
    Check(response.StatusCode == HttpStatusCode.UnprocessableEntity, "Missing bottom was not reported");
}
));

tests.Add(("suggestion supports dress plus shoes using Flutter catalog values", async () =>
{
    using var app = new ApiFactory();
    app.Reply = async (req, ct) =>
    {
        if (req.RequestUri!.AbsolutePath == "/ai/recommend")
            return Samples.FashionAiRecommendJson("single_top3", singleOutfits: [["d1", "g1"]]);
        return await Samples.DefaultPipelineReply(req, ct);
    };
    using var client = app.CreateClient();
    using var response = await client.PostAsJsonAsync("/api/outfit-suggestions", new
    {
        occasion = "casual",
        items = new[] { new { itemId = "d1", name = "Váy", category = "dress" }, new { itemId = "g1", name = "Giày", category = "shoes" } }
    });
    Check(response.IsSuccessStatusCode, "Valid dress outfit was rejected");
}
));

foreach (var code in new[] { HttpStatusCode.TooManyRequests, HttpStatusCode.Forbidden, HttpStatusCode.InternalServerError })
{
    tests.Add(($"suggestion sanitizes provider failure: {code}", async () =>
    {
        using var app = new ApiFactory();
        app.Reply = (_, _) => Task.FromResult(new HttpResponseMessage(code) { Content = new StringContent("SECRET_AND_RAW_PROVIDER_ERROR") });
        using var client = app.CreateClient();
        var req = JsonSerializer.SerializeToNode(Samples.Outfit())!;
        req["preferences"] = "gọn gàng";
        using var response = await client.PostAsJsonAsync("/api/outfit-suggestions", req);
        var expected = code == HttpStatusCode.TooManyRequests ? 429 : code == HttpStatusCode.Forbidden ? 503 : 502;
        Check((int)response.StatusCode == expected, "Wrong error status");
        Check(!(await response.Content.ReadAsStringAsync()).Contains("SECRET_AND_RAW_PROVIDER_ERROR"), "Raw provider error leaked");
        Check(response.Content.Headers.ContentType?.MediaType == "application/problem+json", "Expected ProblemDetails");
    }
    ));
}

tests.Add(("suggestion handles malformed provider JSON", async () =>
{
    using var app = new ApiFactory();
    app.Reply = (_, _) => Task.FromResult(new HttpResponseMessage(HttpStatusCode.OK) { Content = new StringContent("not JSON") });
    using var client = app.CreateClient();
    using var response = await client.PostAsJsonAsync("/api/outfit-suggestions", Samples.Outfit());
    Check(response.StatusCode == HttpStatusCode.BadGateway, "Malformed JSON was not handled");
}
));

foreach (var category in new[] { "bottoms", "one-pieces" })
{
    tests.Add(($"try-on supports category {category}", async () =>
    {
        using var app = new ApiFactory();
        app.Reply = async (request, ct) =>
        {
            if (request.RequestUri!.AbsolutePath.EndsWith("queue/join"))
            {
                var body = await request.Content!.ReadFromJsonAsync<JsonElement>(ct);
                if (body.GetProperty("data")[2].GetString() != category) throw new Exception("Wrong category sent to FASHN");
                if (body.GetProperty("fn_index").GetInt32() != 7) throw new Exception("Hardcoded fn_index");
            }
            return await Samples.FashnReply(request, ct);
        };
        using var client = app.CreateClient();
        using var form = Samples.TryOn(category);
        using var response = await client.PostAsync("/api/try-on", form);
        Check(response.IsSuccessStatusCode, "Supported category rejected");
    }
    ));
}

foreach (var invalid in new[] { "category", "photo-type", "missing-person", "empty-image", "fake-image", "large-image" })
{
    tests.Add(($"try-on rejects invalid upload: {invalid}", async () =>
    {
        using var app = new ApiFactory();
        app.Reply = (_, _) => throw new Exception("Invalid upload reached provider");
        using var client = app.CreateClient();
        using var form = new MultipartFormDataContent();
        if (invalid != "missing-person") form.Add(new ByteArrayContent(Samples.Png), "personImage", "person.png");
        var image = invalid switch { "empty-image" => [], "fake-image" => "not an image"u8.ToArray(), "large-image" => new byte[8 * 1024 * 1024 + 1], _ => Samples.Png };
        form.Add(new ByteArrayContent(image), "garmentImage", "garment.png");
        form.Add(new StringContent(invalid == "category" ? "shoes" : "tops"), "category");
        form.Add(new StringContent(invalid == "photo-type" ? "unknown" : "flat-lay"), "garmentPhotoType");
        form.Add(new StringContent("true"), "consentConfirmed");
        using var response = await client.PostAsync("/api/try-on", form);
        Check((int)response.StatusCode == (invalid == "large-image" ? 413 : 400), $"Unexpected status {response.StatusCode}");
    }
    ));
}

foreach (var failure in new[] { "quota", "queue-full", "closed-stream", "wrong-host", "invalid-result", "other-event", "malformed-data", "bad-upload" })
{
    tests.Add(($"try-on handles provider failure: {failure}", async () =>
    {
        using var app = new ApiFactory();
        app.Reply = (request, ct) =>
        {
            var path = request.RequestUri!.AbsolutePath;
            if (failure == "bad-upload" && path.EndsWith("upload")) return Task.FromResult(new HttpResponseMessage(HttpStatusCode.OK) { Content = JsonContent.Create(Array.Empty<string>()) });
            if (failure == "queue-full" && path.EndsWith("queue/join")) return Task.FromResult(new HttpResponseMessage(HttpStatusCode.ServiceUnavailable) { Content = JsonContent.Create(new { detail = "Queue is full" }) });
            if (path.EndsWith("queue/data"))
            {
                var line = failure switch
                {
                    "quota" => "data: {\"msg\":\"process_completed\",\"event_id\":\"test-event\",\"success\":false,\"output\":{\"error\":\"ZeroGPU quota exceeded SECRET\"}}\n\n",
                    "closed-stream" => "data: {\"msg\":\"heartbeat\"}\n\n",
                    "wrong-host" => "data: {\"msg\":\"process_completed\",\"event_id\":\"test-event\",\"success\":true,\"output\":{\"data\":[{\"url\":\"https://example.com/private.png\"}]}}\n\n",
                    "other-event" => "data: {\"msg\":\"process_completed\",\"event_id\":\"someone-else\",\"success\":true,\"output\":{\"data\":[]}}\n\n",
                    "malformed-data" => "data: invalid-json\n\n",
                    _ => null
                };
                if (line is not null) return Task.FromResult(new HttpResponseMessage(HttpStatusCode.OK) { Content = new StringContent(line) });
            }
            if (failure == "invalid-result" && path.Contains("file=")) return Task.FromResult(new HttpResponseMessage(HttpStatusCode.OK) { Content = new StringContent("not-image") });
            return Samples.FashnReply(request, ct);
        };
        using var client = app.CreateClient();
        using var form = Samples.TryOn();
        using var response = await client.PostAsync("/api/try-on", form);
        Check((int)response.StatusCode == (failure is "quota" or "queue-full" ? 429 : 502), $"Unexpected error {response.StatusCode}");
        Check(!(await response.Content.ReadAsStringAsync()).Contains("SECRET"), "Raw FASHN error leaked");
    }
    ));
}

foreach (var endpoint in new[] { "outfit-suggestions", "try-on" })
{
    tests.Add(($"{endpoint} reports missing key without sending data", async () =>
    {
        using var app = new ApiFactory { GroqKey = "", GeminiKey = "", FashnToken = "" };
        app.Reply = (_, _) => throw new Exception("Missing-key request reached provider");
        using var client = app.CreateClient();
        var outfitWithPref = JsonSerializer.SerializeToNode(Samples.Outfit())!;
        outfitWithPref["preferences"] = "gọn gàng";
        using var request = new HttpRequestMessage(HttpMethod.Post, $"/api/{endpoint}") { Content = endpoint == "try-on" ? Samples.TryOn() : JsonContent.Create(outfitWithPref) };
        using var response = await client.SendAsync(request);
        Check(response.StatusCode == HttpStatusCode.ServiceUnavailable, "Missing key was not reported");
    }
    ));

    tests.Add(($"{endpoint} handles network errors without exposing details", async () =>
    {
        using var app = new ApiFactory();
        app.Reply = (_, _) => throw new HttpRequestException("PRIVATE_NETWORK_DETAILS");
        using var client = app.CreateClient();
        var outfitWithPref = JsonSerializer.SerializeToNode(Samples.Outfit())!;
        outfitWithPref["preferences"] = "gọn gàng";
        using var request = new HttpRequestMessage(HttpMethod.Post, $"/api/{endpoint}") { Content = endpoint == "try-on" ? Samples.TryOn() : JsonContent.Create(outfitWithPref) };
        using var response = await client.SendAsync(request);
        Check(response.StatusCode == HttpStatusCode.BadGateway, "Network error was not handled");
        Check(!(await response.Content.ReadAsStringAsync()).Contains("PRIVATE_NETWORK_DETAILS"), "Network detail leaked");
    }
    ));

    tests.Add(($"{endpoint} can stop waiting when the client cancels", async () =>
    {
        using var app = new ApiFactory();
        app.Reply = async (_, ct) => { await Task.Delay(Timeout.Infinite, ct); throw new Exception("Unreachable"); };
        using var client = app.CreateClient();
        var outfitWithPref = JsonSerializer.SerializeToNode(Samples.Outfit())!;
        outfitWithPref["preferences"] = "gọn gàng";
        using var request = new HttpRequestMessage(HttpMethod.Post, $"/api/{endpoint}") { Content = endpoint == "try-on" ? Samples.TryOn() : JsonContent.Create(outfitWithPref) };
        using var cancellation = new CancellationTokenSource(TimeSpan.FromMilliseconds(100));
        try
        {
            using var response = await client.SendAsync(request, cancellation.Token);
            Check((int)response.StatusCode == 499, "Canceled request returned a result");
        }
        catch (OperationCanceledException) when (cancellation.IsCancellationRequested) { }
    }
    ));

    tests.Add(($"{endpoint} ends on deadline without resubmitting inference", async () =>
    {
        var calls = 0;
        using var app = new ApiFactory { TimeoutSeconds = 1, GeminiKey = "" };
        app.Reply = async (_, ct) => { calls++; await Task.Delay(Timeout.Infinite, ct); throw new Exception("Unreachable"); };
        using var client = app.CreateClient();
        var outfitWithPref = JsonSerializer.SerializeToNode(Samples.Outfit())!;
        outfitWithPref["preferences"] = "gọn gàng";
        using var request = new HttpRequestMessage(HttpMethod.Post, $"/api/{endpoint}") { Content = endpoint == "try-on" ? Samples.TryOn() : JsonContent.Create(outfitWithPref) };
        using var response = await client.SendAsync(request);
        Check(response.StatusCode == HttpStatusCode.GatewayTimeout, $"Expected 504, got {response.StatusCode}");
        Check(calls == 1, "Request was automatically retried");
    }
    ));
}

foreach (var phase in new[] { "queue", "download" })
{
    tests.Add(($"try-on deadline includes waiting for {phase}", async () =>
    {
        var inferenceCount = 0;
        using var app = new ApiFactory { TimeoutSeconds = 1 };
        app.Reply = (request, ct) =>
        {
            var path = request.RequestUri!.AbsolutePath;
            if (path.EndsWith("queue/join")) inferenceCount++;
            if (phase == "queue" && path.EndsWith("queue/data") || phase == "download" && path.Contains("file="))
                return Task.FromResult(new HttpResponseMessage(HttpStatusCode.OK) { Content = new StreamContent(new WaitingStream()) });
            return Samples.FashnReply(request, ct);
        };
        using var client = app.CreateClient();
        using var form = Samples.TryOn();
        using var response = await client.PostAsync("/api/try-on", form);
        Check(response.StatusCode == HttpStatusCode.GatewayTimeout, "Deadline did not cover entire operation");
        Check(inferenceCount == 1, "Inference was not submitted exactly once");
    }
    ));
}

RecognitionChecks.Add(tests);
PlatformChecks.Add(tests);
M1bChecks.Add(tests);
M2aChecks.Add(tests);
M2bChecks.Add(tests);
OutfitTryOnChecks.Add(tests);
LlmFallbackChecks.Add(tests);
AdminChecks.Add(tests);
StylistAgentChecks.Add(tests);
FashionAiIntegrationChecks.Add(tests);
var selected = tests.Where(t => args.Length == 0 || t.Name.Contains(args[0], StringComparison.OrdinalIgnoreCase)).ToList();
if (selected.Count == 0) throw new Exception("No tests matched");
var failures = 0;
foreach (var test in selected)
{
    try { await test.Run(); Console.WriteLine($"PASS {test.Name}"); }
    catch (Exception e) { failures++; Console.WriteLine($"FAIL {test.Name}: {e}"); }
}
Console.WriteLine($"{selected.Count - failures}/{selected.Count} checks passed");
return failures == 0 ? 0 : 1;

static void Check(bool condition, string message)
{
    if (!condition) throw new Exception(message);
}

internal static class Samples
{
    public static readonly byte[] Png = Convert.FromBase64String("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+aH1cAAAAASUVORK5CYII=");

    public static HttpResponseMessage GroqResult(string[] ids) => GroqContent(new
    {
        outfits = new[] { new { itemIds = ids, explanation = "Bộ đơn giản để đi học." } }
    });

    public static HttpResponseMessage GroqContent(object? content) => new(HttpStatusCode.OK)
    {
        Content = JsonContent.Create(new { choices = new[] { new { finish_reason = "stop", message = new { content = JsonSerializer.Serialize(content) } } } })
    };

    public static HttpResponseMessage FashionAiEmbedJson(string itemId = "item-1") => new(HttpStatusCode.OK)
    {
        Content = JsonContent.Create(new
        {
            itemId,
            embeddingInt8Base64 = Convert.ToBase64String(new byte[768]),
            scale = 0.0125,
            dim = 768,
            modelVersion = "marqo-fashionsiglip-75-25-int8-v1",
            embedMode = "image_text_75_25"
        })
    };

    public static HttpResponseMessage FashionAiRecommendJson(
        string mode = "single_top3",
        string status = "ok",
        string[][]? singleOutfits = null,
        (int Index, string DayLabel, string Occasion, string[] ItemIds)[]? days = null,
        string? notice = null,
        object[]? missingItemsCIR = null)
    {
        var outfits = mode == "single_top3"
            ? (singleOutfits ?? [["a1", "q1", "g1"]]).Select(ids => new
            {
                itemIds = ids,
                itemNames = ids,
                scores = new { cp = 0.9, siglip = 0.86, weather = 0.88, memory = 0.8, penalty = 0.0, total = 0.87 }
            }).ToArray()
            : [];

        var weekly = mode == "weekly_no_repeat"
            ? (days ?? [(0, "2026-12-14", "work", ["a1", "q1", "g1"])]).Select(d => new
            {
                dayIndex = d.Index,
                dayLabel = d.DayLabel,
                occasion = d.Occasion,
                weather = new { tempMinC = 24.0, tempMaxC = 31.0, rainProb = 10, uvMax = 6.0 },
                outfit = new
                {
                    itemIds = d.ItemIds,
                    itemNames = d.ItemIds,
                    scores = new { cp = 0.9, siglip = 0.86, weather = 0.88, memory = 0.8, penalty = 0.0, total = 0.87 }
                }
            }).ToArray()
            : [];

        object? travel = mode == "travel_capsule"
            ? new
            {
                capsuleItemIds = (days ?? [(0, "2026-12-14", "casual", ["a1", "q1", "g1"])]).SelectMany(d => d.ItemIds).Distinct().ToArray(),
                capsuleItemNames = (days ?? [(0, "2026-12-14", "casual", ["a1", "q1", "g1"])]).SelectMany(d => d.ItemIds).Distinct().ToArray(),
                totalWearSlots = (days ?? [(0, "2026-12-14", "casual", ["a1", "q1", "g1"])]).Sum(d => d.ItemIds.Length),
                savedItemsCount = 2,
                days = (days ?? [(0, "2026-12-14", "casual", ["a1", "q1", "g1"])]).Select(d => new
                {
                    dayIndex = d.Index,
                    dayLabel = d.DayLabel,
                    occasion = d.Occasion,
                    weather = new { tempMinC = 22.0, tempMaxC = 28.0, rainProb = 20, uvMax = 5.0 },
                    outfit = new
                    {
                        itemIds = d.ItemIds,
                        itemNames = d.ItemIds,
                        scores = new { cp = 0.9, siglip = 0.86, weather = 0.88, memory = 0.8, penalty = 0.0, total = 0.87 }
                    }
                }).ToArray()
            }
            : null;

        return new HttpResponseMessage(HttpStatusCode.OK)
        {
            Content = JsonContent.Create(new
            {
                status,
                notice,
                softRelaxNote = (string?)null,
                conflictNotes = Array.Empty<string>(),
                mode,
                outfits,
                weekly,
                travel,
                missingItemsCIR = missingItemsCIR ?? []
            })
        };
    }

    public static async Task<HttpResponseMessage> DefaultPipelineReply(HttpRequestMessage request, CancellationToken ct)
    {
        var path = request.RequestUri!.AbsolutePath;
        if (path == "/ai/embed-garment")
            return FashionAiEmbedJson();

        if (path == "/ai/recommend")
        {
            var body = await request.Content!.ReadFromJsonAsync<JsonElement>(ct);
            var mode = body.GetProperty("planningGoal").GetProperty("mode").GetString() ?? "single_top3";
            var daysProp = body.GetProperty("days");
            if (mode == "single_top3")
                return FashionAiRecommendJson("single_top3");

            var daySpecs = Enumerable.Range(0, daysProp.GetArrayLength()).Select(i =>
                (i, daysProp[i].GetProperty("dayLabel").GetString() ?? $"Day {i + 1}",
                    daysProp[i].GetProperty("occasion").GetString() ?? "casual",
                    new[] { "a1", "q1", "g1" })).ToArray();
            return FashionAiRecommendJson(mode, days: daySpecs);
        }

        if (request.RequestUri.Host == "api.groq.com")
        {
            var payload = await request.Content!.ReadFromJsonAsync<JsonElement>(ct);
            var schemaName = payload.GetProperty("response_format").GetProperty("json_schema").GetProperty("name").GetString();
            var userMsg = payload.GetProperty("messages")[1].GetProperty("content").GetString()!;
            using var userDoc = JsonDocument.Parse(userMsg);

            if (schemaName == "fashion_intent_parse")
            {
                var dayCount = userDoc.RootElement.GetProperty("days").GetArrayLength();
                return GroqContent(new
                {
                    understood = new[] { "Đi học", "Gọn gàng" },
                    days = Enumerable.Range(0, dayCount).Select(_ => new
                    {
                        hardRules = Array.Empty<object>(),
                        dressCodeColors = Array.Empty<string>(),
                        dressCodeName = (string?)null,
                        softPreferences = Array.Empty<object>(),
                        styleQueryEn = "clean balanced everyday outfit",
                        slotQueriesEn = new
                        {
                            top = "clean shirt",
                            bottom = "tailored trousers",
                            dress = "modest day dress",
                            shoes = "clean sneakers",
                            outerwear = "light blazer"
                        },
                        genderPreference = "any"
                    }).ToArray()
                });
            }

            if (schemaName == "fashion_select_single")
            {
                var candCount = userDoc.RootElement.GetProperty("candidates").GetArrayLength();
                var pickCount = Math.Min(3, candCount);
                return GroqContent(new
                {
                    selected = Enumerable.Range(0, pickCount).Select(i => new
                    {
                        candidateIndex = i,
                        explanation = "Áo trắng phối cùng quần đen và giày trắng tạo tổng thể gọn gàng.",
                        styleBadges = new[] { "Tông trung tính", "Gọn gàng" }
                    }).ToArray()
                });
            }

            if (schemaName == "fashion_select_multiday")
            {
                var daysArr = userDoc.RootElement.GetProperty("days");
                return GroqContent(new
                {
                    days = Enumerable.Range(0, daysArr.GetArrayLength()).Select(i => new
                    {
                        dayIndex = daysArr[i].GetProperty("dayIndex").GetInt32(),
                        candidateIndex = 0,
                        explanation = "Áo trắng phối cùng quần đen và giày trắng tạo tổng thể gọn gàng.",
                        styleBadges = new[] { "Tông trung tính", "Gọn gàng" }
                    }).ToArray()
                });
            }

            if (schemaName == "garment_embed_metadata")
            {
                return GroqContent(new
                {
                    enLabel = "unisex white regular cotton shirt casual",
                    lifeTags = new[] { "unisex", "breathable_hot" }
                });
            }
        }

        if (request.RequestUri.Host == "generativelanguage.googleapis.com")
        {
            var rawBody = await request.Content!.ReadFromJsonAsync<JsonElement>(ct);
            var parts = rawBody.GetProperty("contents")[0].GetProperty("parts");
            var userText = parts[parts.GetArrayLength() - 1].GetProperty("text").GetString() ?? "";
            var reqFields = rawBody.GetProperty("generationConfig").GetProperty("responseJsonSchema").GetProperty("required")
                .EnumerateArray().Select(x => x.GetString()).ToHashSet(StringComparer.Ordinal);
            var isSelectSingle = reqFields.Contains("selected");
            var isSelectMultiday = reqFields.Contains("days") && userText.Contains("\"candidates\"", StringComparison.Ordinal);
            var isEmbedMeta = reqFields.Contains("enLabel");

            object contentObj;
            if (isEmbedMeta)
            {
                contentObj = new { enLabel = "unisex white regular cotton shirt casual", lifeTags = new[] { "unisex", "breathable_hot" } };
            }
            else if (isSelectSingle)
            {
                var candCount = 1;
                try
                {
                    using var doc = JsonDocument.Parse(userText);
                    if (doc.RootElement.TryGetProperty("candidates", out var arr))
                        candCount = Math.Min(3, arr.GetArrayLength());
                }
                catch { }
                contentObj = new
                {
                    selected = Enumerable.Range(0, candCount).Select(i => new
                    {
                        candidateIndex = i,
                        explanation = "Áo trắng phối cùng quần đen và giày trắng gọn gàng.",
                        styleBadges = new[] { "Tông trung tính" }
                    }).ToArray()
                };
            }
            else if (isSelectMultiday)
            {
                var dayIndices = new List<int> { 0 };
                try
                {
                    using var doc = JsonDocument.Parse(userText);
                    if (doc.RootElement.TryGetProperty("days", out var arr))
                    {
                        dayIndices = Enumerable.Range(0, arr.GetArrayLength())
                            .Select(i => arr[i].GetProperty("dayIndex").GetInt32())
                            .ToList();
                    }
                }
                catch { }
                contentObj = new
                {
                    days = dayIndices.Select(di => new
                    {
                        dayIndex = di,
                        candidateIndex = 0,
                        explanation = "Áo trắng phối cùng quần đen và giày trắng gọn gàng.",
                        styleBadges = new[] { "Tông trung tính" }
                    }).ToArray()
                };
            }
            else
            {
                var count = 1;
                try
                {
                    using var doc = JsonDocument.Parse(userText);
                    if (doc.RootElement.TryGetProperty("days", out var arr))
                        count = arr.GetArrayLength();
                }
                catch { }
                contentObj = new
                {
                    understood = new[] { "Đi học", "Gọn gàng" },
                    days = Enumerable.Range(0, count).Select(_ => new
                    {
                        hardRules = Array.Empty<object>(),
                        dressCodeColors = Array.Empty<string>(),
                        dressCodeName = (string?)null,
                        softPreferences = Array.Empty<object>(),
                        styleQueryEn = "clean balanced everyday outfit",
                        slotQueriesEn = new
                        {
                            top = "clean shirt",
                            bottom = "tailored trousers",
                            dress = "modest day dress",
                            shoes = "clean sneakers",
                            outerwear = "light blazer"
                        },
                        genderPreference = "any"
                    }).ToArray()
                };
            }

            return new HttpResponseMessage(HttpStatusCode.OK)
            {
                Content = JsonContent.Create(new
                {
                    candidates = new[]
                    {
                        new { finishReason = "STOP", content = new { parts = new[] { new { text = JsonSerializer.Serialize(contentObj) } } } }
                    }
                })
            };
        }

        return GroqResult(["a1", "q1", "g1"]);
    }

    public static MultipartFormDataContent TryOn(string category = "tops")
    {
        var form = new MultipartFormDataContent();
        form.Add(new ByteArrayContent(Png), "personImage", "person.png");
        form.Add(new ByteArrayContent(Png), "garmentImage", "garment.png");
        form.Add(new StringContent(category), "category");
        form.Add(new StringContent("flat-lay"), "garmentPhotoType");
        form.Add(new StringContent("true"), "consentConfirmed");
        return form;
    }

    public static Task<HttpResponseMessage> FashnReply(HttpRequestMessage request, CancellationToken ct)
    {
        var path = request.RequestUri!.AbsolutePath;
        var response = new HttpResponseMessage(HttpStatusCode.OK);
        response.Content = path switch
        {
            "/gradio_api/upload" => JsonContent.Create(new[] { "/tmp/gradio/input.png" }),
            "/config" => JsonContent.Create(new { dependencies = new[] { new { id = 7, api_name = "try_on" } } }),
            "/gradio_api/queue/join" => JsonContent.Create(new { event_id = "test-event" }),
            "/gradio_api/queue/data" => new StringContent("data: {\"msg\":\"process_completed\",\"event_id\":\"test-event\",\"success\":true,\"output\":{\"data\":[{\"url\":\"https://fashn-ai-fashn-vton-1-5.hf.space/gradio_api/file=/tmp/gradio/result.png\"}]}}\n\n"),
            "/gradio_api/file=/tmp/gradio/result.png" => new ByteArrayContent(Png),
            _ => throw new Exception($"Unexpected provider request: {path}")
        };
        return Task.FromResult(response);
    }

    public static JsonNode OutfitWithOptions()
    {
        var body = JsonSerializer.SerializeToNode(Outfit())!;
        var items = (JsonArray)body["items"]!;
        foreach (var (id, category) in new[]
        {
            ("a2", "top"), ("q2", "pants"), ("s1", "skirt"), ("d1", "dress"), ("g2", "shoes"),
            ("c1", "outerwear"), ("c2", "outerwear"), ("p1", "accessory"), ("p2", "accessory"), ("p3", "accessory"), ("u1", "unknown")
        })
            items.Add(JsonSerializer.SerializeToNode(new { itemId = id, name = id, category }));
        return body;
    }

    public static JsonNode OutfitWithHistory(int seen)
    {
        var body = JsonSerializer.SerializeToNode(Outfit())!;
        var items = (JsonArray)body["items"]!;
        for (var index = 2; index <= 33; index++)
            items.Add(JsonSerializer.SerializeToNode(new { itemId = $"a{index}", name = $"Áo {index}", category = "top" }));
        body["excludedOutfits"] = JsonSerializer.SerializeToNode(Enumerable.Range(1, seen)
            .Select(index => new[] { $"a{index}", "q1", "g1" }).ToArray());
        return body;
    }

    public static object Outfit() => new
    {
        occasion = "study",
        preferences = "",
        items = new[]
        {
            new { itemId = "a1", name = "Áo trắng", category = "top", colors = new[] { "white" } },
            new { itemId = "q1", name = "Quần đen", category = "pants", colors = new[] { "black" } },
            new { itemId = "g1", name = "Giày trắng", category = "shoes", colors = new[] { "white" } }
        }
    };
}

internal sealed class ApiFactory : WebApplicationFactory<ClosetMind.Api.Program>
{
    public string GeminiKey { get; init; } = "fake-gemini-key";
    public string[]? RecognitionProviderOrder { get; init; }
    public int RecognitionTimeoutSeconds { get; init; } = 110;
    public int RecognitionProviderTimeoutSeconds { get; init; } = 55;
    public int TimeoutSeconds { get; init; } = 60;
    public int WeatherTimeoutSeconds { get; init; } = 8;
    public string GroqKey { get; init; } = "fake-groq-key";
    public string GroqKeys { get; init; } = "";
    public string? GroqModel { get; init; }
    public string GeminiKeys { get; init; } = "";
    public string OpenAiCompatEndpointUrl { get; init; } = "";
    public string OpenAiCompatApiKey { get; init; } = "";
    public string OpenAiCompatModel { get; init; } = "";
    public string[]? LlmProviderOrder { get; init; }
    public string[]? CritiqueProviderOrder { get; init; }
    public bool EnableSecondPassReview { get; init; } = true;
    public string FashnToken { get; init; } = "fake-hf-token";
    public string ModalEndpointUrl { get; init; } = "";
    public string ModalSecret { get; init; } = "";
    public string OmniTryEndpointUrl { get; init; } = "";
    public string OmniTrySecret { get; init; } = "";
    public string FalApiKey { get; init; } = "";
    public string CloudinaryCloudName { get; init; } = "";
    public string CloudinaryApiKey { get; init; } = "";
    public string CloudinaryApiSecret { get; init; } = "";
    public string CloudinaryUploadPreset { get; init; } = "";
    public bool RequireAuth { get; init; } = false;
    public string FashionAiBaseUrl { get; init; } = "http://127.0.0.1:8100";
    public string FashionAiApiKey { get; init; } = "fake-fashion-ai-key";
    public string FirebaseProjectId { get; init; } = "closetmind-test";
    public SecurityKey? SigningKey { get; init; }
    public int StandardRateLimit { get; init; } = 1000;
    public int TryOnRateLimit { get; init; } = 1000;
    public int AdminRateLimit { get; init; } = 1000;
    public int StandardDailyPerUser { get; init; } = 10000;
    public int TryOnDailyPerUser { get; init; } = 10000;
    public int TryOnDailyGlobal { get; init; } = 10000;
    public int TryOnMaxConcurrent { get; init; } = 10;
    public string EnvironmentName { get; init; } = "Testing";
    public string[] AdminAllowedEmails { get; init; } = [];
    public string[] AdminAllowedUids { get; init; } = [];
    public string[] AllowedOrigins { get; init; } = [];
    public TimeProvider? Time { get; init; }
    public Func<HttpRequestMessage, CancellationToken, Task<HttpResponseMessage>> Reply { get; set; } = Samples.DefaultPipelineReply;

    protected override void ConfigureWebHost(IWebHostBuilder builder)
    {
        builder.UseContentRoot(Path.GetFullPath(Path.Combine(AppContext.BaseDirectory, "../../../../../src/ClosetMind.Api")));
        builder.UseEnvironment(EnvironmentName);
        builder.ConfigureAppConfiguration((_, config) =>
        {
            var settings = new Dictionary<string, string?>
            {
                ["Auth:Enabled"] = RequireAuth.ToString(),
                ["Auth:FirebaseProjectId"] = FirebaseProjectId,
                ["FashionAi:BaseUrl"] = FashionAiBaseUrl,
                ["FashionAi:ApiKey"] = FashionAiApiKey,
                ["FashionAi:TimeoutSeconds"] = TimeoutSeconds.ToString(),
                ["RateLimit:StandardPerMinute"] = StandardRateLimit.ToString(),
                ["RateLimit:TryOnPerMinute"] = TryOnRateLimit.ToString(),
                ["RateLimit:AdminPerMinute"] = AdminRateLimit.ToString(),
                ["RateLimit:StandardDailyPerUser"] = StandardDailyPerUser.ToString(),
                ["RateLimit:TryOnDailyPerUser"] = TryOnDailyPerUser.ToString(),
                ["RateLimit:TryOnDailyGlobal"] = TryOnDailyGlobal.ToString(),
                ["RateLimit:TryOnMaxConcurrent"] = TryOnMaxConcurrent.ToString(),
                ["Groq:ApiKey"] = GroqKey,
                ["Groq:ApiKeys"] = GroqKeys,
                ["Gemini:ApiKey"] = GeminiKey,
                ["Gemini:ApiKeys"] = GeminiKeys,
                ["OpenAiCompat:EndpointUrl"] = OpenAiCompatEndpointUrl,
                ["OpenAiCompat:ApiKey"] = OpenAiCompatApiKey,
                ["OpenAiCompat:Model"] = OpenAiCompatModel,
                ["Llm:EnableSecondPassReview"] = EnableSecondPassReview.ToString(),
                ["Recognition:TimeoutSeconds"] = RecognitionTimeoutSeconds.ToString(),
                ["Recognition:ProviderTimeoutSeconds"] = RecognitionProviderTimeoutSeconds.ToString(),
                ["Fashn:Token"] = FashnToken,
                ["Modal:EndpointUrl"] = ModalEndpointUrl,
                ["Modal:Secret"] = ModalSecret,
                ["Modal:TimeoutSeconds"] = TimeoutSeconds.ToString(),
                ["OmniTry:EndpointUrl"] = OmniTryEndpointUrl,
                ["OmniTry:Secret"] = OmniTrySecret,
                ["OmniTry:TimeoutSeconds"] = TimeoutSeconds.ToString(),
                ["Fal:ApiKey"] = FalApiKey,
                ["Fal:TimeoutSeconds"] = TimeoutSeconds.ToString(),
                ["TryOn:TimeoutSeconds"] = TimeoutSeconds.ToString(),
                ["Cloudinary:CloudName"] = CloudinaryCloudName,
                ["Cloudinary:ApiKey"] = CloudinaryApiKey,
                ["Cloudinary:ApiSecret"] = CloudinaryApiSecret,
                ["Cloudinary:UploadPreset"] = CloudinaryUploadPreset,
                ["Groq:TimeoutSeconds"] = TimeoutSeconds.ToString(),
                ["Gemini:TimeoutSeconds"] = TimeoutSeconds.ToString(),
                ["Llm:TimeoutSeconds"] = TimeoutSeconds.ToString(),
                ["Weather:TimeoutSeconds"] = WeatherTimeoutSeconds.ToString(),
                ["Fashn:TimeoutSeconds"] = TimeoutSeconds.ToString(),
                ["Logging:LogLevel:Default"] = "None",
                ["Logging:LogLevel:Microsoft.AspNetCore"] = "None"
            };
            for (var i = 0; i < AllowedOrigins.Length; i++)
                settings[$"Cors:AllowedOrigins:{i}"] = AllowedOrigins[i];
            for (var i = 0; i < AdminAllowedEmails.Length; i++)
                settings[$"Admin:AllowedEmails:{i}"] = AdminAllowedEmails[i];
            for (var i = 0; i < AdminAllowedUids.Length; i++)
                settings[$"Admin:AllowedUids:{i}"] = AdminAllowedUids[i];
            if (!string.IsNullOrWhiteSpace(GroqModel))
            {
                settings["Groq:Model"] = GroqModel;
                settings["Groq:FastModel"] = GroqModel;
            }
            if (LlmProviderOrder is { Length: > 0 })
            {
                for (var i = 0; i < LlmProviderOrder.Length; i++)
                    settings[$"Llm:ProviderOrder:{i}"] = LlmProviderOrder[i];
            }
            if (CritiqueProviderOrder is { Length: > 0 })
            {
                for (var i = 0; i < CritiqueProviderOrder.Length; i++)
                    settings[$"Llm:CritiqueProviderOrder:{i}"] = CritiqueProviderOrder[i];
            }
            if (RecognitionProviderOrder is { Length: > 0 })
            {
                for (var i = 0; i < RecognitionProviderOrder.Length; i++)
                    settings[$"Recognition:ProviderOrder:{i}"] = RecognitionProviderOrder[i];
            }
            config.AddInMemoryCollection(settings);
        });
        builder.ConfigureServices(services =>
        {
            services.PostConfigure<ClosetMind.Application.Options.LlmOptions>(options =>
            {
                // Mock checks were written with Groq primary; production appsettings is Gemini-first.
                options.ProviderOrder = LlmProviderOrder is { Length: > 0 }
                    ? LlmProviderOrder
                    : ["groq", "gemini", "openaicompat"];
            });
            if (Time is not null) services.AddSingleton(Time);
            if (RequireAuth && SigningKey is not null)
            {
                var issuer = $"https://securetoken.google.com/{FirebaseProjectId}";
                services.Configure<JwtBearerOptions>(JwtBearerDefaults.AuthenticationScheme, options =>
                {
                    options.Authority = null;
                    options.Configuration = new OpenIdConnectConfiguration
                    {
                        Issuer = issuer,
                        SigningKeys = { SigningKey }
                    };
                    options.TokenValidationParameters.IssuerSigningKey = SigningKey;
                });
            }
            services.AddHttpClient("Groq").ConfigurePrimaryHttpMessageHandler(() => new ProviderHandler(this));
            services.AddHttpClient("Gemini").ConfigurePrimaryHttpMessageHandler(() => new ProviderHandler(this));
            services.AddHttpClient("OpenAiCompat").ConfigurePrimaryHttpMessageHandler(() => new ProviderHandler(this));
            services.AddHttpClient("Fashn").ConfigurePrimaryHttpMessageHandler(() => new ProviderHandler(this));
            services.AddHttpClient("Modal").ConfigurePrimaryHttpMessageHandler(() => new ProviderHandler(this));
            services.AddHttpClient("OmniTry").ConfigurePrimaryHttpMessageHandler(() => new ProviderHandler(this));
            services.AddHttpClient("Fal").ConfigurePrimaryHttpMessageHandler(() => new ProviderHandler(this));
            services.AddHttpClient("Cloudinary").ConfigurePrimaryHttpMessageHandler(() => new ProviderHandler(this));
            services.AddHttpClient("Recognition").ConfigurePrimaryHttpMessageHandler(() => new ProviderHandler(this));
            services.AddHttpClient("OpenMeteo").ConfigurePrimaryHttpMessageHandler(() => new ProviderHandler(this));
            services.AddHttpClient("MetNo").ConfigurePrimaryHttpMessageHandler(() => new ProviderHandler(this));
            services.AddHttpClient("FashionAi").ConfigurePrimaryHttpMessageHandler(() => new ProviderHandler(this));
        });
    }

    private sealed class ProviderHandler(ApiFactory app) : HttpMessageHandler
    {
        protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken ct) => app.Reply(request, ct);
    }
}

internal sealed class WaitingStream : Stream
{
    public override bool CanRead => true;
    public override bool CanSeek => false;
    public override bool CanWrite => false;
    public override long Length => throw new NotSupportedException();
    public override long Position { get => throw new NotSupportedException(); set => throw new NotSupportedException(); }
    public override async ValueTask<int> ReadAsync(Memory<byte> buffer, CancellationToken ct = default)
    {
        await Task.Delay(Timeout.Infinite, ct);
        return 0;
    }
    public override Task<int> ReadAsync(byte[] buffer, int offset, int count, CancellationToken ct) => ReadAsync(buffer.AsMemory(offset, count), ct).AsTask();
    public override int Read(byte[] buffer, int offset, int count) => throw new NotSupportedException();
    public override void Flush() => throw new NotSupportedException();
    public override long Seek(long offset, SeekOrigin origin) => throw new NotSupportedException();
    public override void SetLength(long value) => throw new NotSupportedException();
    public override void Write(byte[] buffer, int offset, int count) => throw new NotSupportedException();
}
