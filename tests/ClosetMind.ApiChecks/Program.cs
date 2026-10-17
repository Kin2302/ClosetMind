using System.Net;
using System.Net.Http.Json;
using System.Text.Json;
using System.Text.Json.Nodes;
using Microsoft.AspNetCore.Hosting;
using Microsoft.AspNetCore.Mvc.Testing;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.DependencyInjection;

var tests = new List<(string Name, Func<Task> Run)>
{
    ("suggestion returns real item IDs without requiring login", async () =>
    {
        using var app = new ApiFactory();
        using var client = app.CreateClient();
        using var response = await client.PostAsJsonAsync("/api/outfit-suggestions", Samples.Outfit());
        Check(response.StatusCode == HttpStatusCode.OK, $"Expected 200, got {response.StatusCode}: {await response.Content.ReadAsStringAsync()}");
        var body = await response.Content.ReadFromJsonAsync<JsonElement>();
        Check(body.GetProperty("itemIds").EnumerateArray().Select(x => x.GetString()).SequenceEqual(["a1", "q1", "g1"]), "Unexpected selected items");
        Check(!string.IsNullOrWhiteSpace(body.GetProperty("explanation").GetString()), "Missing explanation");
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

tests.Add(("suggestion reports missing groups without contacting Groq", async () =>
{
    using var app = new ApiFactory();
    app.Reply = (_, _) => throw new Exception("Incomplete wardrobe reached Groq");
    using var client = app.CreateClient();
    var body = JsonSerializer.SerializeToNode(Samples.Outfit())!;
    ((JsonArray)body["items"]!).RemoveAt(2);
    using var response = await client.PostAsJsonAsync("/api/outfit-suggestions", body);
    Check(response.StatusCode == HttpStatusCode.UnprocessableEntity, "Missing shoes were not reported");
}
));

foreach (var ids in new[] { new[] { "a1", "a1", "g1" }, new[] { "a1", "q1" }, new[] { "a1", "q1", "g1", "u1" } })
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
        using var app = new ApiFactory { GroqKey = "", FashnToken = "" };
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
        using var app = new ApiFactory { TimeoutSeconds = 1 };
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

    public static HttpResponseMessage GroqResult(string[] ids) => new(HttpStatusCode.OK)
    {
        Content = JsonContent.Create(new { choices = new[] { new { message = new { content = JsonSerializer.Serialize(new { itemIds = ids, explanation = "Bộ đơn giản để đi học." }) } } } })
    };

    public static MultipartFormDataContent TryOn(string category = "tops")
    {
        var form = new MultipartFormDataContent();
        form.Add(new ByteArrayContent(Png), "personImage", "person.png");
        form.Add(new ByteArrayContent(Png), "garmentImage", "garment.png");
        form.Add(new StringContent(category), "category");
        form.Add(new StringContent("flat-lay"), "garmentPhotoType");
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

    public static object Outfit() => new
    {
        occasion = "study",
        preferences = "Thoải mái",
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
    public int TimeoutSeconds { get; init; } = 60;
    public string GroqKey { get; init; } = "fake-groq-key";
    public string FashnToken { get; init; } = "fake-hf-token";
    public Func<HttpRequestMessage, CancellationToken, Task<HttpResponseMessage>> Reply { get; set; } =
        (_, _) => Task.FromResult(new HttpResponseMessage(HttpStatusCode.OK)
        {
            Content = JsonContent.Create(new { choices = new[] { new { message = new { content = "{\"itemIds\":[\"a1\",\"q1\",\"g1\"],\"explanation\":\"Bộ đơn giản để đi học.\"}" } } } })
        });

    protected override void ConfigureWebHost(IWebHostBuilder builder)
    {
        builder.UseContentRoot(Path.GetFullPath(Path.Combine(AppContext.BaseDirectory, "../../../../../src/ClosetMind.Api")));
        builder.UseEnvironment("Testing");
        builder.ConfigureAppConfiguration((_, config) => config.AddInMemoryCollection(new Dictionary<string, string?>
        {
            ["Groq:ApiKey"] = GroqKey,
            ["Fashn:Token"] = FashnToken,
            ["Groq:TimeoutSeconds"] = TimeoutSeconds.ToString(),
            ["Fashn:TimeoutSeconds"] = TimeoutSeconds.ToString(),
            ["Logging:LogLevel:Default"] = "None",
            ["Logging:LogLevel:Microsoft.AspNetCore"] = "None"
        }));
        builder.ConfigureServices(services =>
        {
            services.AddHttpClient("Groq").ConfigurePrimaryHttpMessageHandler(() => new ProviderHandler(this));
            services.AddHttpClient("Fashn").ConfigurePrimaryHttpMessageHandler(() => new ProviderHandler(this));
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
