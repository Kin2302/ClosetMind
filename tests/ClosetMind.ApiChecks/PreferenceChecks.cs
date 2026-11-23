using ClosetMind.Api.Models;
using System.Net;
using System.Net.Http.Json;
using System.Text.Json;
using System.Text.Json.Nodes;

internal static class PreferenceChecks
{
    public static void Add(List<(string Name, Func<Task> Run)> tests)
    {
        tests.Add(("preferences require confirmation before selecting outfits", async () =>
        {
            using var app = new ApiFactory();
            app.Reply = (_, _) => Task.FromResult(Samples.GroqContent(new
            {
                rules = new[] { new { mode = "exclude", category = "top", field = "colors", value = "brown" } },
                softPreferences = "", unresolved = Array.Empty<string>()
            }));
            var request = JsonSerializer.SerializeToNode(Samples.Outfit())!;
            request["preferences"] = "ko dùng áo màu nâu";
            using var client = app.CreateClient();
            using var response = await client.PostAsJsonAsync("/api/outfit-suggestions/preferences", request);
            if (response.StatusCode != HttpStatusCode.OK) throw new Exception($"Expected analysis 200, got {response.StatusCode}");
            var result = await response.Content.ReadFromJsonAsync<JsonElement>();
            if (result.GetProperty("status").GetString() != "confirmation_required" ||
                string.IsNullOrWhiteSpace(result.GetProperty("confirmationToken").GetString()))
                throw new Exception("Missing confirmed interpretation");
        }));

        tests.Add(("preferences reject unconfirmed or changed needs without calling Groq", async () =>
        {
            using var app = new ApiFactory();
            using var client = app.CreateClient();
            var request = Request();
            app.Reply = (_, _) => throw new Exception("Unconfirmed request reached provider");
            using var response = await client.PostAsJsonAsync("/api/outfit-suggestions", request);
            Expect(response.StatusCode == HttpStatusCode.Conflict, "Unconfirmed needs were accepted");
        }));

        tests.Add(("preferences prevent brown tops but allow brown pants and reject provider violations", async () =>
        {
            using var app = new ApiFactory();
            using var client = app.CreateClient();
            var request = Request();
            await Confirm(app, client, request, new OutfitRule("exclude", "top", "colors", "brown"));
            var selectionCalls = 0;
            app.Reply = async (message, ct) =>
            {
                selectionCalls++;
                using var payload = JsonDocument.Parse(await message.Content!.ReadAsStringAsync(ct));
                using var input = JsonDocument.Parse(payload.RootElement.GetProperty("messages")[1].GetProperty("content").GetString()!);
                Expect(!input.RootElement.GetProperty("items").EnumerateArray().Any(i => i.GetProperty("itemId").GetString() == "a1"), "Brown top sent to selection model");
                return Samples.GroqContent(new { outfits = new[]
                {
                    new { itemIds = new[] { "a1", "q1" }, explanation = "Bộ vi phạm." },
                    new { itemIds = new[] { "a2", "q1" }, explanation = "Bộ hợp lệ." }
                }});
            };
            using var response = await client.PostAsJsonAsync("/api/outfit-suggestions", request);
            var body = await response.Content.ReadFromJsonAsync<JsonElement>();
            Expect(response.StatusCode == HttpStatusCode.OK && body.GetProperty("outfits").GetArrayLength() == 1 &&
                body.GetProperty("outfits")[0].GetProperty("itemIds")[0].GetString() == "a2", "Violation escaped backend filtering");
            using var again = await client.PostAsJsonAsync("/api/outfit-suggestions", request);
            Expect(again.StatusCode == HttpStatusCode.OK && selectionCalls == 2, "Same needs were analyzed again");
        }));

        foreach (var (name, rule, expected) in new[]
        {
            ("exclude whole outfit color", new ClosetMind.Api.Models.OutfitRule("exclude", "all", "colors", "brown"), "no_matching_outfits"),
            ("require top color across selected outfit", new OutfitRule("require", "top", "colors", "white"), "no_matching_outfits"),
            ("exclude pattern", new OutfitRule("exclude", "top", "pattern", "graphic"), "no_matching_outfits"),
            ("ban every patterned item, not merely require a solid item", new OutfitRule("exclude", "all", "pattern", "patterned"), "no_matching_outfits"),
            ("ban patterned tops with solid pants", new OutfitRule("exclude", "top", "pattern", "patterned"), "no_matching_outfits"),
            ("require fit", new OutfitRule("require", "top", "fit", "oversized"), "no_matching_outfits"),
            ("require style", new OutfitRule("require", "top", "styleTags", "casual"), "ok"),
            ("require subtype", new OutfitRule("require", "top", "subcategory", "Áo thun"), "ok"),
            ("exclude category", new OutfitRule("exclude", "all", "category", "top"), "no_matching_outfits")
        })
        {
            tests.Add(($"preferences enforce {name}", async () =>
            {
                using var app = new ApiFactory();
                using var client = app.CreateClient();
                var request = Request();
                await Confirm(app, client, request, rule);
                app.Reply = (_, _) => Task.FromResult(Samples.GroqResult(["a1", "q1"]));
                using var response = await client.PostAsJsonAsync("/api/outfit-suggestions", request);
                var body = await response.Content.ReadFromJsonAsync<JsonElement>();
                Expect(response.StatusCode == HttpStatusCode.OK && body.GetProperty("status").GetString() == expected,
                    $"Rule not enforced: {await response.Content.ReadAsStringAsync()}");
            }));
        }

        tests.Add(("preferences can require and exclude simultaneously without excluding unrelated missing fields", async () =>
        {
            using var app = new ApiFactory();
            using var client = app.CreateClient();
            var request = Request();
            request["items"]![2]!["pattern"] = null;
            await Confirm(app, client, request, new OutfitRule("exclude", "top", "pattern", "patterned"),
                new OutfitRule("require", "top", "colors", "white"));
            app.Reply = (_, _) => Task.FromResult(Samples.GroqResult(["a2", "q1"]));
            using var response = await client.PostAsJsonAsync("/api/outfit-suggestions", request);
            var body = await response.Content.ReadFromJsonAsync<JsonElement>();
            Expect(response.StatusCode == HttpStatusCode.OK && body.GetProperty("status").GetString() == "ok",
                "Scoped rule excluded a bottom with an unrelated missing field");
        }));

        foreach (var pattern in new string?[] { null, "other" })
        {
            tests.Add(($"preferences exclude unknown pattern {pattern ?? "null"}", async () =>
            {
                using var app = new ApiFactory();
                using var client = app.CreateClient();
                var request = Request();
                request["items"]![1]!["pattern"] = pattern;
                await Confirm(app, client, request, new OutfitRule("exclude", "top", "pattern", "patterned"));
                app.Reply = (_, _) => throw new Exception("Missing pattern was admitted");
                using var response = await client.PostAsJsonAsync("/api/outfit-suggestions", request);
                var body = await response.Content.ReadFromJsonAsync<JsonElement>();
                Expect(body.GetProperty("status").GetString() == "no_matching_outfits" &&
                    body.GetProperty("notice").GetString()!.Contains("1 món"), "Unknown pattern incorrectly passed exclusion");
            }));
        }

        foreach (var failure in new[] { "oversize", "disconnect", "refusal", "incomplete", "rate-limit" })
        {
            tests.Add(($"preferences safely handle analysis {failure} without retry", async () =>
            {
                using var app = new ApiFactory();
                var calls = 0;
                app.Reply = (_, _) =>
                {
                    calls++;
                    return Task.FromResult(failure switch
                    {
                        "oversize" => new HttpResponseMessage(HttpStatusCode.OK) { Content = new StringContent(new string('x', 65537)) },
                        "disconnect" => new HttpResponseMessage(HttpStatusCode.OK) { Content = new StreamContent(new BrokenPreferenceStream()) },
                        "rate-limit" => new HttpResponseMessage(HttpStatusCode.TooManyRequests),
                        _ => new HttpResponseMessage(HttpStatusCode.OK) { Content = JsonContent.Create(new { choices = new[]
                        { new { finish_reason = failure == "incomplete" ? "length" : "stop", message = new { content = "{}", refusal = "PRIVATE_PROVIDER_BODY" } } } }) }
                    });
                };
                using var client = app.CreateClient();
                using var response = await client.PostAsJsonAsync("/api/outfit-suggestions/preferences", Request());
                Expect(response.StatusCode == (failure == "rate-limit" ? HttpStatusCode.TooManyRequests : HttpStatusCode.BadGateway),
                    $"Wrong analysis error: {response.StatusCode}");
                Expect(calls == 1 && !(await response.Content.ReadAsStringAsync()).Contains("PRIVATE_PROVIDER_BODY"), "Retried or exposed provider body");
            }));
        }

        tests.Add(("preferences omit unknown relevant metadata with a notice", async () =>
        {
            using var app = new ApiFactory();
            using var client = app.CreateClient();
            var request = Request();
            request["items"]![1]!["colors"] = new JsonArray();
            await Confirm(app, client, request, new OutfitRule("exclude", "top", "colors", "brown"));
            app.Reply = (_, _) => throw new Exception("No usable top should reach selection");
            using var response = await client.PostAsJsonAsync("/api/outfit-suggestions", request);
            var body = await response.Content.ReadFromJsonAsync<JsonElement>();
            Expect(body.GetProperty("status").GetString() == "no_matching_outfits" &&
                body.GetProperty("notice").GetString()!.Contains("1 món"), "Missing field treated as satisfying exclusion");
        }));

        foreach (var change in new[] { "preferences", "occasion", "token" })
        {
            tests.Add(($"preferences detect changed {change} without calling provider", async () =>
            {
                using var app = new ApiFactory();
                using var client = app.CreateClient();
                var request = Request();
                await Confirm(app, client, request, new OutfitRule("exclude", "top", "colors", "brown"));
                if (change == "token") request["confirmationToken"] = request["confirmationToken"]!.GetValue<string>() + "tampered";
                else request[change] = change == "occasion" ? "work" : "không dùng màu đỏ";
                app.Reply = (_, _) => throw new Exception("Changed interpretation reached provider");
                using var response = await client.PostAsJsonAsync("/api/outfit-suggestions", request);
                Expect(response.StatusCode == HttpStatusCode.Conflict, "Stale/tampered interpretation accepted");
            }));
        }

        foreach (var kind in new[] { "unsupported", "unknown value", "empty", "contradiction", "null rule", "unsupported field" })
        {
            tests.Add(($"preferences ask for clarification for {kind}", async () =>
            {
                using var app = new ApiFactory();
                using var client = app.CreateClient();
                object?[] rules = kind switch
                {
                    "unknown value" => [new { mode = "exclude", category = "top", field = "colors", value = "gold" }],
                    "unsupported field" => [new { mode = "require", category = "top", field = "material", value = "cotton" }],
                    "contradiction" => [new { mode = "exclude", category = "top", field = "colors", value = "brown" }, new { mode = "require", category = "top", field = "colors", value = "brown" }],
                    "null rule" => [null], _ => []
                };
                app.Reply = (_, _) => Task.FromResult(Samples.GroqContent(new
                { rules, softPreferences = "", unresolved = kind == "unsupported" ? new[] { "Chưa kiểm được tôn dáng; hãy sửa hoặc bỏ." } : [] }));
                using var response = await client.PostAsJsonAsync("/api/outfit-suggestions/preferences", Request());
                var result = await response.Content.ReadFromJsonAsync<JsonElement>();
                Expect(response.StatusCode == HttpStatusCode.OK && result.GetProperty("status").GetString() == "needs_clarification" &&
                    result.GetProperty("confirmationToken").ValueKind == JsonValueKind.Null, "Unsupported request was silently weakened");
            }));
        }
    }

    private static JsonNode Request() => JsonSerializer.SerializeToNode(new
    {
        occasion = "study", preferences = "ko dùng áo màu nâu",
        items = new[]
        {
            new { itemId = "a1", name = "Áo nâu", category = "top", colors = new[] { "brown" }, pattern = "graphic", fit = "regular", subcategory = "Áo thun", styleTags = new[] { "casual" } },
            new { itemId = "a2", name = "Áo trắng", category = "top", colors = new[] { "white" }, pattern = "solid", fit = "regular", subcategory = "Áo thun", styleTags = new[] { "casual" } },
            new { itemId = "q1", name = "Quần nâu", category = "pants", colors = new[] { "brown" }, pattern = "solid", fit = "regular", subcategory = "Quần dài", styleTags = new[] { "casual" } }
        }
    })!;

    private static async Task Confirm(ApiFactory app, HttpClient client, JsonNode request, params ClosetMind.Api.Models.OutfitRule[] rules)
    {
        app.Reply = (_, _) => Task.FromResult(Samples.GroqContent(new { rules, softPreferences = "", unresolved = Array.Empty<string>() }));
        using var response = await client.PostAsJsonAsync("/api/outfit-suggestions/preferences", request);
        var body = await response.Content.ReadFromJsonAsync<JsonElement>();
        Expect(response.StatusCode == HttpStatusCode.OK && body.GetProperty("status").GetString() == "confirmation_required",
            $"Analysis failed: {await response.Content.ReadAsStringAsync()}");
        request["confirmationToken"] = body.GetProperty("confirmationToken").GetString();
    }

    private static void Expect(bool condition, string message)
    {
        if (!condition) throw new Exception(message);
    }
}

internal sealed class BrokenPreferenceStream : Stream
{
    public override bool CanRead => true;
    public override bool CanSeek => false;
    public override bool CanWrite => false;
    public override long Length => throw new NotSupportedException();
    public override long Position { get => throw new NotSupportedException(); set => throw new NotSupportedException(); }
    public override ValueTask<int> ReadAsync(Memory<byte> buffer, CancellationToken ct = default) =>
        throw new HttpIOException(HttpRequestError.ResponseEnded, "PRIVATE_PROVIDER_BODY");
    public override int Read(byte[] buffer, int offset, int count) => throw new NotSupportedException();
    public override void Flush() => throw new NotSupportedException();
    public override long Seek(long offset, SeekOrigin origin) => throw new NotSupportedException();
    public override void SetLength(long value) => throw new NotSupportedException();
    public override void Write(byte[] buffer, int offset, int count) => throw new NotSupportedException();
}
