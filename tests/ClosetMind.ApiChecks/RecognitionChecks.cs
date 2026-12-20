using System.Net;
using System.Net.Http.Json;
using System.Text.Json;

internal static class RecognitionChecks
{
    internal static void Add(List<(string Name, Func<Task> Run)> tests)
    {
        tests.Add(("recognition sends one image to Gemini and returns an editable draft", async () =>
        {
            using var app = new ApiFactory();
            var calls = 0;
            app.Reply = async (request, ct) =>
            {
                calls++;
                Check(request.RequestUri!.Host == "generativelanguage.googleapis.com", "Gemini must be first");
                Check(request.RequestUri.AbsolutePath.EndsWith("/gemini-3.5-flash-lite:generateContent"), "Wrong recognition model for selected free quota");
                Check(!request.RequestUri.Query.Contains("key"), "API key leaked into URL");
                Check(request.Headers.Contains("x-goog-api-key"), "Missing Gemini authentication");
                var body = await request.Content!.ReadFromJsonAsync<JsonElement>(ct);
                var image = body.GetProperty("contents")[0].GetProperty("parts")[1].GetProperty("inlineData");
                Check(image.GetProperty("mimeType").GetString() == "image/png", "Wrong MIME");
                Check(Convert.FromBase64String(image.GetProperty("data").GetString()!).SequenceEqual(Samples.Png), "Image changed");
                return GeminiResult();
            };
            using var client = app.CreateClient();
            using var form = Image();
            using var response = await client.PostAsync("/api/garment-recognition", form);
            Check(response.StatusCode == HttpStatusCode.OK, $"Expected 200, got {response.StatusCode}");
            var result = await response.Content.ReadFromJsonAsync<JsonElement>();
            Check(result.GetProperty("name").GetString() == "Áo trắng", "Wrong draft");
            Check(result.GetProperty("imageStatus").GetString() == "single", "Wrong image status");
            Check(result.TryGetProperty("occasions", out var occEl) && occEl.EnumerateArray().Select(x => x.GetString()).SequenceEqual(["work", "casual"]), "Missing or unexpected occasions");
            Check(response.Headers.CacheControl?.NoStore == true, "Draft may be cached");
            Check(calls == 1, "Successful recognition called another provider");
        }
        ));

        foreach (var failure in new[] { "429", "500", "502", "503", "504", "network", "timeout", "body-timeout", "body-network" })
        {
            tests.Add(($"recognition falls back once after {failure}", async () =>
            {
                using var app = new ApiFactory { RecognitionProviderTimeoutSeconds = 1 };
                var calls = new List<string>();
                app.Reply = async (request, ct) =>
                {
                    calls.Add(request.RequestUri!.Host);
                    if (calls.Count == 1)
                    {
                        if (failure == "network") throw new HttpRequestException("private network data");
                        if (failure == "timeout") await Task.Delay(Timeout.Infinite, ct);
                        if (failure == "body-timeout") return new HttpResponseMessage(HttpStatusCode.OK) { Content = new StreamContent(new WaitingStream()) };
                        if (failure == "body-network") return new HttpResponseMessage(HttpStatusCode.OK) { Content = new StreamContent(new BrokenResponseStream()) };
                        return new HttpResponseMessage((HttpStatusCode)int.Parse(failure));
                    }
                    Check(request.Headers.Authorization?.Scheme == "Bearer", "Groq auth missing");
                    var payload = await request.Content!.ReadFromJsonAsync<JsonElement>(ct);
                    Check(payload.GetProperty("model").GetString() == "qwen/qwen3.8-27b", "Used outfit model for vision");
                    Check(payload.GetProperty("max_completion_tokens").GetInt32() == 1024, "Groq max_completion_tokens mismatch");
                    Check(payload.GetProperty("response_format").GetProperty("json_schema").GetProperty("strict").GetBoolean(), "Missing strict schema");
                    return GroqResult();
                };
                using var client = app.CreateClient();
                using var form = Image();
                using var response = await client.PostAsync("/api/garment-recognition", form);
                Check(response.StatusCode == HttpStatusCode.OK, $"Fallback failed: {response.StatusCode}");
                Check(calls.SequenceEqual(new[] { "generativelanguage.googleapis.com", "api.groq.com" }), "Wrong order or repeated inference");
            }
            ));
        }

        foreach (var status in new[] { 400, 401, 403, 404, 413, 422, 501 })
        {
            tests.Add(($"recognition does not hide provider error {status} with fallback", async () =>
            {
                using var app = new ApiFactory();
                var calls = 0;
                app.Reply = (_, _) => { calls++; return Task.FromResult(new HttpResponseMessage((HttpStatusCode)status) { Content = new StringContent("private body key=secret") }); };
                using var client = app.CreateClient();
                using var form = Image();
                using var response = await client.PostAsync("/api/garment-recognition", form);
                Check(!response.IsSuccessStatusCode && calls == 1, "Configuration/input error triggered fallback");
                Check(!(await response.Content.ReadAsStringAsync()).Contains("secret"), "Leaked provider error body");
            }
            ));
        }

        foreach (var failure in new[] { "json", "fields", "catalog", "truncated", "safety", "oversize", "unicode-length" })
        {
            tests.Add(($"recognition rejects {failure} output without fallback", async () =>
            {
                using var app = new ApiFactory();
                var calls = 0;
                app.Reply = (_, _) =>
                {
                    calls++;
                    object payload = Draft();
                    if (failure == "fields") payload = new { imageStatus = "single" };
                    if (failure is "catalog" or "unicode-length")
                    {
                        var node = JsonSerializer.SerializeToNode(Draft())!;
                        node[failure == "catalog" ? "category" : "name"] = failure == "catalog" ? "invented" : new string('Á', 121);
                        payload = node;
                    }
                    var response = failure switch
                    {
                        "json" => new HttpResponseMessage(HttpStatusCode.OK) { Content = new StringContent("{invalid") },
                        "truncated" => new HttpResponseMessage(HttpStatusCode.OK) { Content = JsonContent.Create(new { candidates = new[] { new { finishReason = "MAX_TOKENS" } } }) },
                        "safety" => new HttpResponseMessage(HttpStatusCode.OK) { Content = JsonContent.Create(new { promptFeedback = new { blockReason = "SAFETY" } }) },
                        "oversize" => new HttpResponseMessage(HttpStatusCode.OK) { Content = new StringContent(new string('x', 65537)) },
                        _ => GeminiResult(payload)
                    };
                    return Task.FromResult(response);
                };
                using var client = app.CreateClient();
                using var form = Image();
                using var response = await client.PostAsync("/api/garment-recognition", form);
                Check(response.StatusCode == HttpStatusCode.BadGateway && calls == 1, "Bad output accepted or retried");
            }
            ));
        }

        foreach (var status in new[] { "multiple", "none", "unclear" })
        {
            tests.Add(($"recognition returns {status} as a result without fallback", async () =>
            {
                using var app = new ApiFactory();
                var calls = 0;
                app.Reply = (_, _) => { calls++; return Task.FromResult(GeminiResult(Draft(status))); };
                using var client = app.CreateClient();
                using var form = Image();
                using var response = await client.PostAsync("/api/garment-recognition", form);
                var body = await response.Content.ReadFromJsonAsync<JsonElement>();
                Check(response.StatusCode == HttpStatusCode.OK && body.GetProperty("imageStatus").GetString() == status && calls == 1, "Business result triggered fallback");
                Check(body.GetProperty("name").GetString() == "" && body.GetProperty("colors").GetArrayLength() == 0, "Non-single output applied metadata");
            }
            ));
        }

        foreach (var bytes in new[] { Array.Empty<byte>(), new byte[] { 1, 2, 3 }, new byte[5 * 1024 * 1024 + 1] })
        {
            tests.Add(($"recognition rejects invalid input of {bytes.Length} bytes before provider", async () =>
            {
                using var app = new ApiFactory();
                var calls = 0;
                app.Reply = (_, _) => { calls++; return Task.FromResult(GeminiResult()); };
                using var client = app.CreateClient();
                using var form = Image(bytes);
                using var response = await client.PostAsync("/api/garment-recognition", form);
                Check(response.StatusCode == (bytes.Length > 5 * 1024 * 1024 ? HttpStatusCode.RequestEntityTooLarge : HttpStatusCode.BadRequest), "Invalid image was accepted");
                Check(calls == 0, "Invalid input reached provider");
            }
            ));
        }

        tests.Add(("recognition missing image never calls provider", async () =>
        {
            using var app = new ApiFactory();
            app.Reply = (_, _) => throw new Exception("Unexpected provider call");
            using var client = app.CreateClient();
            using var form = new MultipartFormDataContent();
            using var response = await client.PostAsync("/api/garment-recognition", form);
            Check(response.StatusCode == HttpStatusCode.BadRequest, "Missing image accepted");
        }
        ));

        tests.Add(("recognition missing Gemini key fails before fallback", async () =>
        {
            using var app = new ApiFactory { GeminiKey = "" };
            var calls = 0;
            app.Reply = (_, _) => { calls++; return Task.FromResult(GeminiResult()); };
            using var client = app.CreateClient();
            using var form = Image();
            using var response = await client.PostAsync("/api/garment-recognition", form);
            Check(response.StatusCode == HttpStatusCode.ServiceUnavailable && calls == 0, "Missing key invoked provider");
        }
        ));

        tests.Add(("recognition both limited returns 429 with no third call", async () =>
        {
            using var app = new ApiFactory();
            var calls = 0;
            app.Reply = (_, _) => { calls++; return Task.FromResult(new HttpResponseMessage(HttpStatusCode.TooManyRequests)); };
            using var client = app.CreateClient();
            using var form = Image();
            using var response = await client.PostAsync("/api/garment-recognition", form);
            Check(response.StatusCode == HttpStatusCode.TooManyRequests && calls == 2, "Fallback loop or wrong final error");
        }
        ));

        tests.Add(("recognition broken Groq response after fallback returns safe 502", async () =>
        {
            using var app = new ApiFactory();
            var calls = 0;
            app.Reply = (_, _) => Task.FromResult(++calls == 1
                ? new HttpResponseMessage(HttpStatusCode.TooManyRequests)
                : new HttpResponseMessage(HttpStatusCode.OK) { Content = new StreamContent(new BrokenResponseStream()) });
            using var client = app.CreateClient();
            using var form = Image();
            using var response = await client.PostAsync("/api/garment-recognition", form);
            Check(response.StatusCode == HttpStatusCode.BadGateway && calls == 2, "Broken fallback response retried or mapped incorrectly");
            Check(!(await response.Content.ReadAsStringAsync()).Contains("private"), "Transport details leaked");
        }
        ));

        tests.Add(("recognition cancellation after Groq starts never calls a third provider", async () =>
        {
            using var app = new ApiFactory();
            var started = new TaskCompletionSource(TaskCreationOptions.RunContinuationsAsynchronously);
            var calls = 0;
            app.Reply = async (_, ct) =>
            {
                if (++calls == 1) return new HttpResponseMessage(HttpStatusCode.TooManyRequests);
                started.SetResult();
                await Task.Delay(Timeout.Infinite, ct);
                throw new Exception("Unreachable");
            };
            using var client = app.CreateClient();
            using var form = Image();
            using var cancelled = new CancellationTokenSource();
            var pending = client.PostAsync("/api/garment-recognition", form, cancelled.Token);
            await started.Task.WaitAsync(TimeSpan.FromSeconds(5));
            cancelled.Cancel();
            try { using var response = await pending; Check((int)response.StatusCode == 499, "Canceled response was successful"); }
            catch (OperationCanceledException) when (cancelled.IsCancellationRequested) { }
            Check(calls == 2, "Cancellation repeated inference");
        }
        ));

        tests.Add(("recognition common deadline does not start fallback", async () =>
        {
            using var app = new ApiFactory { RecognitionTimeoutSeconds = 1, RecognitionProviderTimeoutSeconds = 2 };
            var calls = 0;
            app.Reply = async (_, ct) => { calls++; await Task.Delay(Timeout.Infinite, ct); throw new Exception("Unreachable"); };
            using var client = app.CreateClient();
            using var form = Image();
            using var response = await client.PostAsync("/api/garment-recognition", form);
            Check(response.StatusCode == HttpStatusCode.GatewayTimeout && calls == 1, "Fallback started after deadline");
        }
        ));

        tests.Add(("recognition caller cancellation never starts fallback", async () =>
        {
            using var app = new ApiFactory();
            var started = new TaskCompletionSource(TaskCreationOptions.RunContinuationsAsynchronously);
            var calls = 0;
            app.Reply = async (_, ct) => { calls++; started.SetResult(); await Task.Delay(Timeout.Infinite, ct); throw new Exception("Unreachable"); };
            using var client = app.CreateClient();
            using var form = Image();
            using var cancelled = new CancellationTokenSource();
            var pending = client.PostAsync("/api/garment-recognition", form, cancelled.Token);
            await started.Task.WaitAsync(TimeSpan.FromSeconds(5));
            cancelled.Cancel();
            try { using var response = await pending; Check((int)response.StatusCode == 499, "Canceled response was successful"); }
            catch (OperationCanceledException) when (cancelled.IsCancellationRequested) { }
            Check(calls == 1, "Cancellation started fallback");
        }
        ));

        tests.Add(("recognition respects configured ProviderOrder with groq primary and gemini fallback", async () =>
        {
            using var app = new ApiFactory { RecognitionProviderOrder = ["groq", "gemini"] };
            var calls = new List<string>();
            app.Reply = async (request, ct) =>
            {
                calls.Add(request.RequestUri!.Host);
                if (calls.Count == 1)
                {
                    var payload = await request.Content!.ReadFromJsonAsync<JsonElement>(ct);
                    Check(payload.GetProperty("max_completion_tokens").GetInt32() <= 1024, "Groq max_completion_tokens too high");
                    return new HttpResponseMessage(HttpStatusCode.TooManyRequests);
                }
                return GeminiResult();
            };
            using var client = app.CreateClient();
            using var form = Image();
            using var response = await client.PostAsync("/api/garment-recognition", form);
            Check(response.StatusCode == HttpStatusCode.OK, $"Configured ProviderOrder failed: {response.StatusCode} [{string.Join(",", calls)}] {await response.Content.ReadAsStringAsync()}");
            Check(calls.SequenceEqual(new[] { "api.groq.com", "generativelanguage.googleapis.com" }), "ProviderOrder was not respected");
        }
        ));
    }

    internal static object Draft(string status = "single") => new
    {
        imageStatus = status,
        name = "Áo trắng",
        category = "top",
        subcategory = (string?)null,
        colors = new[] { "white" },
        pattern = "solid",
        fit = (string?)null,
        details = new[] { "Cổ tròn" },
        styleTags = Array.Empty<string>(),
        formality = "casual",
        weatherWeight = "light",
        enLabel = "white round-neck casual t-shirt",
        lifeTags = new[] { "unisex", "breathable_hot" },
        occasions = new[] { "work", "casual" }
    };

    internal static HttpResponseMessage GeminiResult(object? draft = null) => new(HttpStatusCode.OK)
    {
        Content = JsonContent.Create(new { candidates = new[] { new { finishReason = "STOP", content = new { parts = new[] { new { text = JsonSerializer.Serialize(draft ?? Draft()) } } } } } })
    };

    private static HttpResponseMessage GroqResult() => new(HttpStatusCode.OK)
    {
        Content = JsonContent.Create(new { choices = new[] { new { finish_reason = "stop", message = new { content = JsonSerializer.Serialize(Draft()) } } } })
    };

    internal static MultipartFormDataContent Image(byte[]? bytes = null)
    {
        var form = new MultipartFormDataContent();
        form.Add(new ByteArrayContent(bytes ?? Samples.Png), "image", "garment.png");
        return form;
    }

    private static void Check(bool condition, string message)
    {
        if (!condition) throw new Exception(message);
    }

    private sealed class BrokenResponseStream : MemoryStream
    {
        public override ValueTask<int> ReadAsync(Memory<byte> buffer, CancellationToken ct = default) =>
            ValueTask.FromException<int>(new HttpIOException(HttpRequestError.ResponseEnded, "private broken provider response"));
    }
}
