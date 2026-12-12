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
        using var response = await client.PostAsJsonAsync("/api/outfit-suggestions", Samples.Outfit());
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

tests.Add(("suggestion excludes previously returned main items while allowing shared items", async () =>
{
    using var app = new ApiFactory();
    var calls = 0;
    app.Reply = async (message, ct) =>
    {
        calls++;
        var payload = await message.Content!.ReadFromJsonAsync<JsonElement>(ct);
        var input = JsonDocument.Parse(payload.GetProperty("messages")[1].GetProperty("content").GetString()!);
        using (input)
        {
            Check(input.RootElement.GetProperty("excludedOutfits")[0][0].GetString() == "g1", "History did not reach the provider");
            Check(input.RootElement.GetProperty("maxOutfits").GetInt32() == 3, "Wrong requested outfit limit");
        }
        return Samples.GroqContent(new
        {
            outfits = new[]
            {
                new { itemIds = new[] { "a1", "q1", "g1", "c1" }, explanation = "Bộ cũ thêm áo khoác." },
                new { itemIds = new[] { "a2", "q1", "g1" }, explanation = "Bộ mới dùng lại quần và giày." }
            }
        });
    };
    var request = Samples.OutfitWithOptions();
    request["excludedOutfits"] = JsonSerializer.SerializeToNode(new[] { new[] { "g1", "a1", "q1" } });
    using var client = app.CreateClient();
    using var response = await client.PostAsJsonAsync("/api/outfit-suggestions", request);
    Check(response.StatusCode == HttpStatusCode.OK, $"Expected new outfit: {await response.Content.ReadAsStringAsync()}");
    var result = await response.Content.ReadFromJsonAsync<JsonElement>();
    var outfits = result.GetProperty("outfits");
    Check(result.GetProperty("status").GetString() == "ok" && outfits.GetArrayLength() == 1, "Old outfit was not excluded");
    Check(outfits[0].GetProperty("itemIds")[0].GetString() == "a2", "Shared items prevented the new outfit");
    Check(calls == 1, "Filtering caused another provider call");
}
));

tests.Add(("suggestion reports no new outfits when all valid choices were previously seen", async () =>
{
    using var app = new ApiFactory();
    var calls = 0;
    app.Reply = (_, _) => { calls++; return Task.FromResult(Samples.GroqResult(["a1", "q1", "g1"])); };
    var request = JsonSerializer.SerializeToNode(Samples.Outfit())!;
    request["excludedOutfits"] = JsonSerializer.SerializeToNode(new[] { new[] { "a1", "q1", "g1" } });
    using var client = app.CreateClient();
    using var response = await client.PostAsJsonAsync("/api/outfit-suggestions", request);
    Check(response.StatusCode == HttpStatusCode.OK, "Seen outfits were treated as a provider error");
    var result = await response.Content.ReadFromJsonAsync<JsonElement>();
    Check(result.GetProperty("status").GetString() == "no_new_outfits" && result.GetProperty("outfits").GetArrayLength() == 0,
        "Expected an explicit empty result without claiming exhaustion");
    Check(calls == 1, "No new outfits caused an automatic retry");
}
));

foreach (var (seen, expected) in new[] { (28, 2), (29, 1), (30, 0) })
{
    tests.Add(($"suggestion respects session limit with {seen} previously returned outfits", async () =>
    {
        using var app = new ApiFactory { GroqKey = seen == 30 ? "" : "fake-groq-key" };
        var calls = 0;
        app.Reply = async (message, ct) =>
        {
            calls++;
            var payload = await message.Content!.ReadFromJsonAsync<JsonElement>(ct);
            using var input = JsonDocument.Parse(payload.GetProperty("messages")[1].GetProperty("content").GetString()!);
            Check(input.RootElement.GetProperty("maxOutfits").GetInt32() == expected, "Prompt exceeded remaining session capacity");
            return Samples.GroqContent(new
            {
                outfits = new[]
                {
                    new { itemIds = new[] { "a31", "q1", "g1" }, explanation = "Bộ mới 1." },
                    new { itemIds = new[] { "a32", "q1", "g1" }, explanation = "Bộ mới 2." },
                    new { itemIds = new[] { "a33", "q1", "g1" }, explanation = "Bộ mới 3." }
                }
            });
        };
        using var client = app.CreateClient();
        using var response = await client.PostAsJsonAsync("/api/outfit-suggestions", Samples.OutfitWithHistory(seen));
        Check(response.StatusCode == HttpStatusCode.OK, $"Unexpected limit response: {await response.Content.ReadAsStringAsync()}");
        var body = await response.Content.ReadFromJsonAsync<JsonElement>();
        Check(body.GetProperty("status").GetString() == (seen == 30 ? "session_limit_reached" : "ok"), "Wrong session status");
        Check(body.GetProperty("outfits").GetArrayLength() == expected, "Session exceeded 30 distinct outfits");
        Check(calls == (seen == 30 ? 0 : 1), "Wrong provider call count near the session limit");
    }
    ));
}

tests.Add(("suggestion rejects an excluded outfit with an invented item before calling Groq", async () =>
{
    using var app = new ApiFactory();
    var calls = 0;
    app.Reply = (_, _) => { calls++; return Task.FromResult(Samples.GroqResult(["a1", "q1", "g1"])); };
    var request = JsonSerializer.SerializeToNode(Samples.Outfit())!;
    request["excludedOutfits"] = JsonSerializer.SerializeToNode(new[] { new[] { "invented", "q1", "g1" } });
    using var client = app.CreateClient();
    using var response = await client.PostAsJsonAsync("/api/outfit-suggestions", request);
    Check(response.StatusCode == HttpStatusCode.BadRequest, "Invented history ID was accepted");
    Check(calls == 0, "Invalid history reached Groq");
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
    ("single ID", "[[\"g1\"]]"),
    ("optional ID", "[[\"a1\",\"q1\",\"g1\",\"c1\"]]"),
    ("accessory instead of shoes", "[[\"d1\",\"p1\"]]"),
    ("unknown ID category", "[[\"u1\",\"g1\"]]"),
    ("missing bottom", "[[\"a1\",\"g1\"]]"),
    ("two tops", "[[\"a1\",\"a2\",\"g1\"]]"),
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
        Check(calls == 0, "Invalid exclusion input reached Groq");
    }
    ));
}

foreach (var (name, json, expected) in new[]
{
    ("empty provider list", """{"outfits":[]}""", HttpStatusCode.OK),
    ("old outfit with a malformed entry", """{"outfits":[42,{"itemIds":["a1","q1","g1"],"explanation":"Bộ cũ."}]}""", HttpStatusCode.OK),
    ("old outfit with accessory", """{"outfits":[{"itemIds":["g1","q1","a1","p1"],"explanation":"Bộ cũ thêm túi."}]}""", HttpStatusCode.OK),
    ("all invalid outfits", """{"outfits":[{"itemIds":["invented","q1","g1"],"explanation":"Sai mã."},42]}""", HttpStatusCode.BadGateway),
    ("empty object outfit", """{"outfits":[{}]}""", HttpStatusCode.BadGateway),
    ("missing provider list", "{}", HttpStatusCode.BadGateway),
    ("null provider list", """{"outfits":null}""", HttpStatusCode.BadGateway),
    ("wrong provider list type", """{"outfits":{}}""", HttpStatusCode.BadGateway),
    ("null provider root", "null", HttpStatusCode.BadGateway)
})
{
    tests.Add(($"suggestion distinguishes empty results from bad output with history: {name}", async () =>
    {
        using var app = new ApiFactory();
        var calls = 0;
        app.Reply = (_, _) => { calls++; return Task.FromResult(Samples.GroqContent(JsonNode.Parse(json))); };
        var request = Samples.OutfitWithOptions();
        request["excludedOutfits"] = JsonSerializer.SerializeToNode(new[] { new[] { "a1", "q1", "g1" } });
        using var client = app.CreateClient();
        using var response = await client.PostAsJsonAsync("/api/outfit-suggestions", request);
        Check(response.StatusCode == expected, $"Wrong result classification: {await response.Content.ReadAsStringAsync()}");
        if (expected == HttpStatusCode.OK)
        {
            var body = await response.Content.ReadFromJsonAsync<JsonElement>();
            Check(body.GetProperty("status").GetString() == "no_new_outfits" && body.GetProperty("outfits").GetArrayLength() == 0,
                "Empty alternative result was not explicit");
        }
        else Check(response.Content.Headers.ContentType?.MediaType == "application/problem+json", "Bad output did not remain an error");
        Check(calls == 1, "Empty or bad results caused a retry");
    }
    ));
}

foreach (var ids in new[] { new[] { "d1", "g1" }, new[] { "a1", "s1", "g1" } })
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
        Check(body.GetProperty("status").GetString() == "ok" && body.GetProperty("outfits").GetArrayLength() == 1,
            "A different main selection was excluded");
    }
    ));
}

tests.Add(("suggestion permits another manual request after no new outfits", async () =>
{
    using var app = new ApiFactory();
    var calls = 0;
    app.Reply = (_, _) => Task.FromResult(++calls == 1 ? Samples.GroqContent(new { outfits = Array.Empty<object>() }) : Samples.GroqResult(["a2", "q1", "g1"]));
    var request = Samples.OutfitWithOptions();
    request["excludedOutfits"] = JsonSerializer.SerializeToNode(new[] { new[] { "a1", "q1", "g1" } });
    using var client = app.CreateClient();
    using var first = await client.PostAsJsonAsync("/api/outfit-suggestions", request);
    Check(first.IsSuccessStatusCode && calls == 1, "First empty result retried or failed");
    Check((await first.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("status").GetString() == "no_new_outfits", "Expected no new outfits first");
    using var second = await client.PostAsJsonAsync("/api/outfit-suggestions", request);
    Check(second.IsSuccessStatusCode && calls == 2, "Manual retry was blocked or automatically repeated");
    Check((await second.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("status").GetString() == "ok", "Manual retry could not return a new outfit");
}
));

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
    app.Reply = (_, _) => throw new Exception("Invalid capped request reached Groq");
    var request = Samples.OutfitWithHistory(30);
    request["excludedOutfits"]![29]![0] = "invented";
    using var client = app.CreateClient();
    using var response = await client.PostAsJsonAsync("/api/outfit-suggestions", request);
    Check(response.StatusCode == HttpStatusCode.BadRequest, "Invalid history was accepted as a completed session");
}
));

tests.Add(("suggestion excludes all returned outfits across rounds and allows a fresh session", async () =>
{
    using var app = new ApiFactory();
    var calls = 0;
    app.Reply = (_, _) => Task.FromResult(Samples.GroqContent(new
    {
        outfits = (++calls == 2 ? new[] { "a1", "a2", "a3", "a4", "a5", "a6" } : new[] { "a1", "a2", "a3" })
            .Select(id => new { itemIds = new[] { id, "q1", "g1" }, explanation = $"Bộ {id}." }).ToArray()
    }));
    var request = Samples.OutfitWithHistory(0);
    using var client = app.CreateClient();
    using var first = await client.PostAsJsonAsync("/api/outfit-suggestions", request);
    Check(first.IsSuccessStatusCode, "First request failed");
    var firstBody = await first.Content.ReadFromJsonAsync<JsonElement>();
    var history = firstBody.GetProperty("outfits").EnumerateArray().Select(outfit =>
        outfit.GetProperty("itemIds").EnumerateArray().Select(id => id.GetString()!).ToArray()).ToArray();
    Check(history.Length == 3 && history[0][0] == "a1", "Expected initial three outfits");
    request["excludedOutfits"] = JsonSerializer.SerializeToNode(history);
    using var second = await client.PostAsJsonAsync("/api/outfit-suggestions", request);
    Check(second.IsSuccessStatusCode, "Second request failed");
    var secondBody = await second.Content.ReadFromJsonAsync<JsonElement>();
    Check(secondBody.GetProperty("outfits").EnumerateArray().Select(outfit => outfit.GetProperty("itemIds")[0].GetString())
        .SequenceEqual(new[] { "a4", "a5", "a6" }), "Prior results consumed the new-result limit or were repeated");
    request["excludedOutfits"] = new JsonArray();
    using var fresh = await client.PostAsJsonAsync("/api/outfit-suggestions", request);
    Check(fresh.IsSuccessStatusCode && calls == 3, "Fresh session failed or requests retried");
    var freshBody = await fresh.Content.ReadFromJsonAsync<JsonElement>();
    Check(freshBody.GetProperty("outfits")[0].GetProperty("itemIds")[0].GetString() == "a1", "Server retained history after the client reset");
}
));

foreach (var (failure, expected, expectedCalls) in new[]
{
    ("quota", 429, 1), ("forbidden", 503, 1), ("network", 502, 1), ("timeout", 504, 1),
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
        using var response = await client.PostAsJsonAsync("/api/outfit-suggestions", Samples.OutfitWithHistory(1));
        Check((int)response.StatusCode == expected, "Provider failure was mistaken for no new outfits");
        Check(response.Content.Headers.ContentType?.MediaType == "application/problem+json", "Expected error ProblemDetails");
        Check(!(await response.Content.ReadAsStringAsync()).Contains("RAW_PROVIDER_DETAILS"), "Provider details leaked");
        Check(calls == expectedCalls, "Provider failure triggered an unexpected call or retry");
    }
    ));
}

tests.Add(("suggestion keeps valid outfits when another outfit is invalid", async () =>
{
    using var app = new ApiFactory();
    var calls = 0;
    app.Reply = (_, _) =>
    {
        calls++;
        return Task.FromResult(Samples.GroqContent(new
        {
            outfits = new[]
            {
                new { itemIds = new[] { "a1", "q1", "g1" }, explanation = "Bộ thứ nhất." },
                new { itemIds = new[] { "invented", "q1", "g1" }, explanation = "Bộ không hợp lệ." },
                new { itemIds = new[] { "a2", "q1", "g1" }, explanation = "Bộ thứ hai." }
            }
        }));
    };
    var request = JsonSerializer.SerializeToNode(Samples.Outfit())!;
    ((JsonArray)request["items"]!).Add(JsonSerializer.SerializeToNode(new { itemId = "a2", name = "Áo xanh", category = "top" }));
    using var client = app.CreateClient();
    using var response = await client.PostAsJsonAsync("/api/outfit-suggestions", request);
    Check(response.StatusCode == HttpStatusCode.OK, "A bad outfit discarded the valid outfits");
    var outfits = (await response.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("outfits");
    Check(outfits.GetArrayLength() == 2, "Expected the two valid outfits");
    Check(outfits[0].GetProperty("explanation").GetString() == "Bộ thứ nhất." &&
        outfits[1].GetProperty("explanation").GetString() == "Bộ thứ hai.", "Provider order or explanations changed");
    Check(calls == 1, "Incomplete results caused another provider call");
}
));

tests.Add(("suggestion keeps a valid outfit beside malformed entries", async () =>
{
    using var app = new ApiFactory();
    app.Reply = (_, _) => Task.FromResult(Samples.GroqContent(new
    {
        outfits = new object?[]
        {
            null,
            "not an outfit",
            new { itemIds = "not an array", explanation = "Sai kiểu." },
            new { itemIds = new[] { "a1", "q1", "g1" }, explanation = 42 },
            new { itemIds = new[] { "a1", "q1", "g1" }, explanation = "Bộ hợp lệ." }
        }
    }));
    using var client = app.CreateClient();
    using var response = await client.PostAsJsonAsync("/api/outfit-suggestions", Samples.Outfit());
    Check(response.StatusCode == HttpStatusCode.OK, "A malformed entry discarded the valid outfit");
    var outfits = (await response.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("outfits");
    Check(outfits.GetArrayLength() == 1 && outfits[0].GetProperty("explanation").GetString() == "Bộ hợp lệ.", "Malformed entries were retained");
}
));

tests.Add(("suggestion deduplicates main items regardless of order or optional items", async () =>
{
    using var app = new ApiFactory();
    var calls = 0;
    app.Reply = (_, _) =>
    {
        calls++;
        return Task.FromResult(Samples.GroqContent(new
        {
            outfits = new[]
            {
                new { itemIds = new[] { "a1", "q1", "g1" }, explanation = "Giữ bộ đầu tiên." },
                new { itemIds = new[] { "g1", "a1", "q1" }, explanation = "Chỉ đảo thứ tự." },
                new { itemIds = new[] { "a1", "q1", "g1", "c1" }, explanation = "Chỉ thêm áo khoác." },
                new { itemIds = new[] { "a1", "q1", "g1", "p1" }, explanation = "Chỉ thêm phụ kiện." },
                new { itemIds = new[] { "a2", "q1", "g1", "p1" }, explanation = "Đổi áo chính." }
            }
        }));
    };
    var request = JsonSerializer.SerializeToNode(Samples.Outfit())!;
    var items = (JsonArray)request["items"]!;
    items.Add(JsonSerializer.SerializeToNode(new { itemId = "a2", name = "Áo xanh", category = "top" }));
    items.Add(JsonSerializer.SerializeToNode(new { itemId = "c1", name = "Áo khoác", category = "outerwear" }));
    items.Add(JsonSerializer.SerializeToNode(new { itemId = "p1", name = "Túi", category = "accessory" }));
    using var client = app.CreateClient();
    using var response = await client.PostAsJsonAsync("/api/outfit-suggestions", request);
    Check(response.StatusCode == HttpStatusCode.OK, "Valid alternatives were rejected");
    var outfits = (await response.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("outfits");
    Check(outfits.GetArrayLength() == 2, "Outfits differing only by order or optional items were counted separately");
    Check(outfits[0].GetProperty("explanation").GetString() == "Giữ bộ đầu tiên." &&
        outfits[1].GetProperty("explanation").GetString() == "Đổi áo chính.", "Did not preserve the first valid choice of each main outfit");
    Check(calls == 1, "Duplicate results caused a retry");
}
));

foreach (var (returnedCount, expectedCount) in new[] { (2, 2), (3, 3), (4, 3) })
{
    tests.Add(($"suggestion returns {expectedCount} outfits from {returnedCount} valid alternatives", async () =>
    {
        using var app = new ApiFactory();
        var calls = 0;
        app.Reply = (_, _) =>
        {
            calls++;
            return Task.FromResult(Samples.GroqContent(new
            {
                outfits = Enumerable.Range(1, returnedCount).Select(index => new
                {
                    itemIds = new[] { $"a{index}", "q1", "g1" },
                    explanation = $"Bộ {index}."
                }).ToArray()
            }));
        };
        var request = JsonSerializer.SerializeToNode(Samples.Outfit())!;
        var items = (JsonArray)request["items"]!;
        foreach (var id in new[] { "a2", "a3", "a4" })
            items.Add(JsonSerializer.SerializeToNode(new { itemId = id, name = "Áo khác", category = "top" }));
        using var client = app.CreateClient();
        using var response = await client.PostAsJsonAsync("/api/outfit-suggestions", request);
        Check(response.StatusCode == HttpStatusCode.OK, "Valid alternatives were rejected");
        var outfits = (await response.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("outfits");
        Check(outfits.GetArrayLength() == expectedCount, "Wrong number of returned outfits");
        var expectedIds = new[] { "a1", "a2", "a3" }.Take(expectedCount);
        Check(outfits.EnumerateArray().Select(outfit => outfit.GetProperty("itemIds")[0].GetString()).SequenceEqual(expectedIds), "Did not preserve the first available alternatives");
        Check(calls == 1, "Alternatives were requested in separate provider calls");
    }
    ));
}

foreach (var (name, json) in new[]
{
    ("missing IDs", """{"explanation":"Sai."}"""),
    ("null IDs", """{"itemIds":null,"explanation":"Sai."}"""),
    ("null ID", """{"itemIds":["a1",null,"g1"],"explanation":"Sai."}"""),
    ("empty ID", """{"itemIds":["","q1","g1"],"explanation":"Sai."}"""),
    ("numeric ID", """{"itemIds":[42,"q1","g1"],"explanation":"Sai."}"""),
    ("missing explanation", """{"itemIds":["a1","q1","g1"]}"""),
    ("blank explanation", """{"itemIds":["a1","q1","g1"],"explanation":"   "}"""),
    ("duplicate ID", """{"itemIds":["a1","a1","g1"],"explanation":"Sai."}"""),
    ("missing bottom", """{"itemIds":["a1","g1"],"explanation":"Sai."}"""),
    ("unknown item", """{"itemIds":["a1","q1","g1","u1"],"explanation":"Sai."}"""),
    ("two tops", """{"itemIds":["a1","a2","q1","g1"],"explanation":"Sai."}"""),
    ("dress with separates", """{"itemIds":["a1","q1","d1","g1"],"explanation":"Sai."}"""),
    ("two outerwear", """{"itemIds":["a1","q1","g1","c1","c2"],"explanation":"Sai."}"""),
    ("three accessories", """{"itemIds":["a1","q1","g1","p1","p2","p3"],"explanation":"Sai."}"""),
    ("too many items", """{"itemIds":["a1","q1","g1","c1","p1","p2","p3"],"explanation":"Sai."}"""),
    ("too few items", """{"itemIds":["g1"],"explanation":"Sai."}"""),
    ("long explanation", JsonSerializer.Serialize(new { itemIds = new[] { "a1", "q1", "g1" }, explanation = new string('x', 1001) }))
})
{
    tests.Add(($"suggestion skips invalid entry and keeps the next valid outfit: {name}", async () =>
    {
        using var app = new ApiFactory();
        app.Reply = (_, _) => Task.FromResult(Samples.GroqContent(new
        {
            outfits = new[]
            {
                JsonNode.Parse(json),
                JsonSerializer.SerializeToNode(new { itemIds = new[] { "a1", "q1", "g1" }, explanation = "Bộ đúng." })
            }
        }));
        using var client = app.CreateClient();
        using var response = await client.PostAsJsonAsync("/api/outfit-suggestions", Samples.OutfitWithOptions());
        Check(response.StatusCode == HttpStatusCode.OK, "A bad entry discarded the valid outfit");
        var outfits = (await response.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("outfits");
        Check(outfits.GetArrayLength() == 1 && outfits[0].GetProperty("explanation").GetString() == "Bộ đúng.", "Invalid entry survived validation or suppressed the next outfit");
    }
    ));
}

foreach (var (name, json) in new[]
{
    ("missing list", "{}"),
    ("empty list", """{"outfits":[]}"""),
    ("null list", """{"outfits":null}"""),
    ("object list", """{"outfits":{}}"""),
    ("null root", "null"),
    ("array root", "[]"),
    ("all malformed", """{"outfits":[null,42,{},"bad"]}""")
})
{
    tests.Add(($"suggestion reports invalid result without retry: {name}", async () =>
    {
        using var app = new ApiFactory();
        var calls = 0;
        app.Reply = (_, _) => { calls++; return Task.FromResult(Samples.GroqContent(JsonNode.Parse(json))); };
        using var client = app.CreateClient();
        using var response = await client.PostAsJsonAsync("/api/outfit-suggestions", Samples.Outfit());
        Check(response.StatusCode == HttpStatusCode.BadGateway, "Invalid result did not return 502");
        Check(response.Content.Headers.ContentType?.MediaType == "application/problem+json", "Expected safe ProblemDetails");
        Check(calls == 1, "Invalid result was automatically retried");
    }
    ));
}

foreach (var ids in new[] { new[] { "a1", "q2", "g1" }, new[] { "a1", "s1", "g1" }, new[] { "a1", "q1", "g2" }, new[] { "d1", "g1" } })
{
    tests.Add(($"suggestion retains a different main selection: {string.Join(',', ids)}", async () =>
    {
        using var app = new ApiFactory();
        app.Reply = (_, _) => Task.FromResult(Samples.GroqContent(new
        {
            outfits = new[]
            {
                new { itemIds = new[] { "a1", "q1", "g1" }, explanation = "Bộ đầu." },
                new { itemIds = ids, explanation = "Bộ khác món chính." }
            }
        }));
        using var client = app.CreateClient();
        using var response = await client.PostAsJsonAsync("/api/outfit-suggestions", Samples.OutfitWithOptions());
        Check(response.StatusCode == HttpStatusCode.OK, "Valid main selection was rejected");
        var outfits = (await response.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("outfits");
        Check(outfits.GetArrayLength() == 2 && outfits[1].GetProperty("itemIds").EnumerateArray().Select(id => id.GetString()).SequenceEqual(ids), "Different main outfit was treated as duplicate");
    }
    ));
}

tests.Add(("suggestion supports optional item limits in both outfit structures", async () =>
{
    using var app = new ApiFactory();
    app.Reply = (_, _) => Task.FromResult(Samples.GroqContent(new
    {
        outfits = new[]
        {
            new { itemIds = new[] { "a1", "q1", "g1", "c1", "p1", "p2" }, explanation = "Bộ áo quần." },
            new { itemIds = new[] { "d1", "g1", "c1", "p1", "p2" }, explanation = "Bộ váy liền." }
        }
    }));
    using var client = app.CreateClient();
    using var response = await client.PostAsJsonAsync("/api/outfit-suggestions", Samples.OutfitWithOptions());
    Check(response.IsSuccessStatusCode, "Valid optional items were rejected");
    var outfits = (await response.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("outfits");
    Check(outfits.GetArrayLength() == 2 && outfits[0].GetProperty("itemIds").GetArrayLength() == 6 &&
        outfits[1].GetProperty("itemIds").GetArrayLength() == 5, "Optional items were lost");
}
));

tests.Add(("suggestion requests a structured list using only known item IDs", async () =>
{
    using var app = new ApiFactory();
    app.Reply = async (request, ct) =>
    {
        var body = await request.Content!.ReadFromJsonAsync<JsonElement>(ct);
        var format = body.GetProperty("response_format");
        Check(format.GetProperty("type").GetString() == "json_schema", "Expected JSON schema request");
        var definition = format.GetProperty("json_schema");
        Check(definition.GetProperty("strict").GetBoolean(), "Strict output was disabled");
        var schema = definition.GetProperty("schema");
        Check(!schema.GetProperty("additionalProperties").GetBoolean(), "Root schema permits extra properties");
        var list = schema.GetProperty("properties").GetProperty("outfits");
        Check(list.GetProperty("type").GetString() == "array", "Provider schema still requests one outfit");
        var outfit = list.GetProperty("items");
        Check(!outfit.GetProperty("additionalProperties").GetBoolean(), "Outfit schema permits extra properties");
        var ids = outfit.GetProperty("properties").GetProperty("itemIds").GetProperty("items").GetProperty("enum")
            .EnumerateArray().Select(id => id.GetString()).ToArray();
        Check(ids.Contains("a1") && ids.Contains("d1") && !ids.Contains("u1"), "Unknown or missing IDs in provider allowlist");
        return Samples.GroqResult(["a1", "q1", "g1"]);
    };
    using var client = app.CreateClient();
    using var response = await client.PostAsJsonAsync("/api/outfit-suggestions", Samples.OutfitWithOptions());
    Check(response.IsSuccessStatusCode, "Provider request schema check failed");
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
    tests.Add(($"suggestion accepts two tops and one {bottomCategory} without shoes and excludes seen pairs", async () =>
    {
        using var app = new ApiFactory();
        var calls = 0;
        app.Reply = (_, _) =>
        {
            calls++;
            return Task.FromResult(Samples.GroqContent(new
            {
                outfits = new[]
                {
                    new { itemIds = new[] { "a1", "q1" }, explanation = "Bộ này kết hợp các màu trắng, đen." },
                    new { itemIds = new[] { "a2", "q1" }, explanation = "Bộ này kết hợp các màu xanh dương, đen." }
                }
            }));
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
        request["excludedOutfits"] = JsonSerializer.SerializeToNode(new[] { new[] { "a1", "q1" } });
        using var more = await client.PostAsJsonAsync("/api/outfit-suggestions", request);
        Check(more.StatusCode == HttpStatusCode.OK, "History without shoes was rejected");
        var next = await more.Content.ReadFromJsonAsync<JsonElement>();
        Check(next.GetProperty("outfits").GetArrayLength() == 1 &&
            next.GetProperty("outfits")[0].GetProperty("itemIds")[0].GetString() == "a2", "Seen shirt-bottom pair was not excluded");
        request["excludedOutfits"] = JsonSerializer.SerializeToNode(new[] { new[] { "a1", "q1" }, new[] { "a2", "q1" } });
        using var exhausted = await client.PostAsJsonAsync("/api/outfit-suggestions", request);
        var last = await exhausted.Content.ReadFromJsonAsync<JsonElement>();
        Check(exhausted.StatusCode == HttpStatusCode.OK && last.GetProperty("status").GetString() == "no_new_outfits", "Expected no new pairs");
        Check(calls == 3, "Shoe-free requests retried automatically");
    }));
}

tests.Add(("suggestion reports missing groups without contacting Groq", async () =>
{
    using var app = new ApiFactory();
    app.Reply = (_, _) => throw new Exception("Incomplete wardrobe reached Groq");
    using var client = app.CreateClient();
    var body = JsonSerializer.SerializeToNode(Samples.Outfit())!;
    ((JsonArray)body["items"]!).RemoveAt(1);
    using var response = await client.PostAsJsonAsync("/api/outfit-suggestions", body);
    Check(response.StatusCode == HttpStatusCode.UnprocessableEntity, "Missing bottom was not reported");
}
));

foreach (var ids in new[] { new[] { "a1", "a1", "g1" }, new[] { "a1", "g1" }, new[] { "a1", "q1", "g1", "u1" } })
{
    tests.Add(($"suggestion rejects invalid selection: {string.Join(',', ids)}", async () =>
    {
        using var app = new ApiFactory();
        app.Reply = (_, _) => Task.FromResult(Samples.GroqResult(ids));
        using var client = app.CreateClient();
        var body = JsonSerializer.SerializeToNode(Samples.Outfit())!;
        ((JsonArray)body["items"]!).Add(JsonSerializer.SerializeToNode(new { itemId = "u1", name = "Chưa rõ", category = "unknown" }));
        using var response = await client.PostAsJsonAsync("/api/outfit-suggestions", body);
        Check(response.StatusCode == HttpStatusCode.BadGateway, "Invalid group combination was accepted");
    }
    ));
}

tests.Add(("suggestion supports dress plus shoes using Flutter catalog values", async () =>
{
    using var app = new ApiFactory();
    app.Reply = (_, _) => Task.FromResult(Samples.GroqResult(["d1", "g1"]));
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
        using var response = await client.PostAsJsonAsync("/api/outfit-suggestions", Samples.Outfit());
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
        using var request = new HttpRequestMessage(HttpMethod.Post, $"/api/{endpoint}") { Content = endpoint == "try-on" ? Samples.TryOn() : JsonContent.Create(Samples.Outfit()) };
        using var response = await client.SendAsync(request);
        Check(response.StatusCode == HttpStatusCode.ServiceUnavailable, "Missing key was not reported");
    }
    ));

    tests.Add(($"{endpoint} handles network errors without exposing details", async () =>
    {
        using var app = new ApiFactory();
        app.Reply = (_, _) => throw new HttpRequestException("PRIVATE_NETWORK_DETAILS");
        using var client = app.CreateClient();
        using var request = new HttpRequestMessage(HttpMethod.Post, $"/api/{endpoint}") { Content = endpoint == "try-on" ? Samples.TryOn() : JsonContent.Create(Samples.Outfit()) };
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
        using var request = new HttpRequestMessage(HttpMethod.Post, $"/api/{endpoint}") { Content = endpoint == "try-on" ? Samples.TryOn() : JsonContent.Create(Samples.Outfit()) };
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
        using var request = new HttpRequestMessage(HttpMethod.Post, $"/api/{endpoint}") { Content = endpoint == "try-on" ? Samples.TryOn() : JsonContent.Create(Samples.Outfit()) };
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
PreferenceChecks.Add(tests);
PlatformChecks.Add(tests);
M1bChecks.Add(tests);
M2aChecks.Add(tests);
M2bChecks.Add(tests);
OutfitTryOnChecks.Add(tests);
LlmFallbackChecks.Add(tests);
AdminChecks.Add(tests);
StylistAgentChecks.Add(tests);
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
    public string FirebaseProjectId { get; init; } = "closetmind-test";
    public SecurityKey? SigningKey { get; init; }
    public string ConfirmationTokenSecret { get; init; } = "test-confirmation-token-secret-at-least-32-bytes!";
    public int ConfirmationTokenTtlMinutes { get; init; } = 60;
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
    public Func<HttpRequestMessage, CancellationToken, Task<HttpResponseMessage>> Reply { get; set; } =
        (_, _) => Task.FromResult(Samples.GroqResult(["a1", "q1", "g1"]));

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
                ["ConfirmationToken:Secret"] = ConfirmationTokenSecret,
                ["ConfirmationToken:TtlMinutes"] = ConfirmationTokenTtlMinutes.ToString(),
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
                settings["Groq:Model"] = GroqModel;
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
