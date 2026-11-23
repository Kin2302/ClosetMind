using System.Net;
using System.Net.Http.Headers;
using System.Text.Json;
using ClosetMind.Api.Models;
using Microsoft.Extensions.Options;

namespace ClosetMind.Api.Services;

public sealed class GarmentRecognitionService(
    IHttpClientFactory clients, IOptions<GeminiOptions> gemini,
    IOptions<GroqOptions> groq, IOptions<RecognitionOptions> recognition)
{
    private const int MaxImageBytes = 5 * 1024 * 1024;
    private const int MaxResponseBytes = 64 * 1024;

    public async Task<GarmentRecognitionResult> RecognizeAsync(IFormFile image, CancellationToken ct)
    {
        using var deadline = CancellationTokenSource.CreateLinkedTokenSource(ct);
        deadline.CancelAfter(TimeSpan.FromSeconds(recognition.Value.TimeoutSeconds));
        var token = deadline.Token;
        if (image.Length is <= 0 or > MaxImageBytes)
            throw new AiProviderException(image.Length > MaxImageBytes ? 413 : 400, "Chọn một ảnh JPEG/PNG/WebP tối đa 5 MiB.");
        await using var input = image.OpenReadStream();
        var bytes = await ReadLimitedAsync(input, MaxImageBytes, token, imageInput: true);
        var mime = ImageMimeType(bytes);
        var base64 = Convert.ToBase64String(bytes);
        using var client = clients.CreateClient("Recognition");

        try
        {
            return await RequestAsync(client, useGemini: true, base64, mime, token);
        }
        catch (TransientRecognitionException) { }
        catch (HttpRequestException) when (!token.IsCancellationRequested) { }
        catch (IOException) when (!token.IsCancellationRequested) { }
        catch (OperationCanceledException) when (!token.IsCancellationRequested) { }

        // Tối đa một lần chuyển; lỗi cấu hình/JSON/từ chối không đi qua đây.
        token.ThrowIfCancellationRequested();
        try
        {
            return await RequestAsync(client, useGemini: false, base64, mime, token);
        }
        catch (TransientRecognitionException error)
        {
            throw new AiProviderException(error.StatusCode, error.StatusCode == 429
                ? "Dịch vụ AI đang giới hạn lượt dùng. Bạn có thể nhập tay hoặc thử lại sau."
                : "Dịch vụ AI chưa sẵn sàng. Bạn có thể nhập tay hoặc thử lại sau.");
        }
        catch (IOException)
        {
            throw new AiProviderException(502, "Mất kết nối khi đọc kết quả AI. Bạn có thể nhập tay hoặc thử lại.");
        }
    }

    private async Task<GarmentRecognitionResult> RequestAsync(HttpClient client, bool useGemini, string base64, string mime, CancellationToken ct)
    {
        var key = useGemini ? gemini.Value.ApiKey : groq.Value.ApiKey;
        var model = useGemini ? gemini.Value.Model : recognition.Value.GroqModel;
        if (string.IsNullOrWhiteSpace(key))
            throw new AiProviderException(503, useGemini ? "Chưa cấu hình Gemini:ApiKey trên API." : "Chưa cấu hình Groq:ApiKey trên API.");
        using var attempt = CancellationTokenSource.CreateLinkedTokenSource(ct);
        attempt.CancelAfter(TimeSpan.FromSeconds(recognition.Value.ProviderTimeoutSeconds));
        var token = attempt.Token;
        var endpoint = useGemini
            ? $"https://generativelanguage.googleapis.com/v1beta/models/{Uri.EscapeDataString(model)}:generateContent"
            : "https://api.groq.com/openai/v1/chat/completions";
        using var request = new HttpRequestMessage(HttpMethod.Post, endpoint);
        if (useGemini)
        {
            request.Headers.Add("x-goog-api-key", key);
            request.Content = JsonContent.Create(new
            {
                contents = new[] { new { role = "user", parts = new object[] {
                    new { text = GarmentRecognitionResult.Prompt }, new { inlineData = new { mimeType = mime, data = base64 } } } } },
                generationConfig = new
                {
                    responseMimeType = "application/json",
                    responseJsonSchema = GarmentRecognitionResult.Schema(),
                    maxOutputTokens = 2048,
                    thinkingConfig = new { thinkingLevel = "LOW" }
                }
            });
        }
        else
        {
            request.Headers.Authorization = new AuthenticationHeaderValue("Bearer", key);
            request.Content = JsonContent.Create(new
            {
                model,
                messages = new[] { new { role = "user", content = new object[] {
                    new { type = "text", text = GarmentRecognitionResult.Prompt },
                    new { type = "image_url", image_url = new { url = $"data:{mime};base64,{base64}" } } } } },
                response_format = new { type = "json_schema", json_schema = new { name = "garment", strict = true, schema = GarmentRecognitionResult.Schema() } },
                max_completion_tokens = 2048,
                reasoning_effort = "none"
            });
        }
        using var response = await client.SendAsync(request, HttpCompletionOption.ResponseHeadersRead, token);
        token.ThrowIfCancellationRequested();
        if (response.StatusCode == HttpStatusCode.TooManyRequests ||
            response.StatusCode is HttpStatusCode.InternalServerError or HttpStatusCode.BadGateway or HttpStatusCode.ServiceUnavailable or HttpStatusCode.GatewayTimeout)
            throw new TransientRecognitionException(response.StatusCode == HttpStatusCode.TooManyRequests ? 429 : 502);
        AiProviderException.EnsureSuccess(response);
        await using var stream = await response.Content.ReadAsStreamAsync(token);
        var payload = await ReadLimitedAsync(stream, MaxResponseBytes, token);
        token.ThrowIfCancellationRequested();
        try
        {
            using var document = JsonDocument.Parse(payload);
            var root = document.RootElement;
            string text;
            if (useGemini)
            {
                if (root.TryGetProperty("promptFeedback", out var feedback) && feedback.TryGetProperty("blockReason", out _))
                    throw new FormatException();
                var candidate = root.GetProperty("candidates")[0];
                if (candidate.GetProperty("finishReason").GetString() != "STOP") throw new FormatException();
                text = string.Concat(candidate.GetProperty("content").GetProperty("parts").EnumerateArray()
                    .Where(part => !(part.TryGetProperty("thought", out var thought) && thought.ValueKind == JsonValueKind.True))
                    .Select(part => part.GetProperty("text").GetString()));
            }
            else
            {
                var choice = root.GetProperty("choices")[0];
                if (choice.GetProperty("finish_reason").GetString() != "stop") throw new FormatException();
                var message = choice.GetProperty("message");
                if (message.TryGetProperty("refusal", out var refusal) && refusal.ValueKind != JsonValueKind.Null) throw new FormatException();
                text = message.GetProperty("content").GetString() ?? throw new FormatException();
            }
            var result = GarmentRecognitionResult.Parse(text);
            token.ThrowIfCancellationRequested();
            return result;
        }
        catch (Exception error) when (error is JsonException or FormatException or InvalidOperationException or KeyNotFoundException or IndexOutOfRangeException)
        {
            throw new AiProviderException(502, "AI chưa trả thông tin hợp lệ. Bạn có thể nhập tay hoặc thử lại.");
        }
    }

    private static async Task<byte[]> ReadLimitedAsync(Stream stream, int limit, CancellationToken ct, bool imageInput = false)
    {
        using var output = new MemoryStream();
        var buffer = new byte[8192];
        int count;
        while ((count = await stream.ReadAsync(buffer, ct)) > 0)
        {
            if (output.Length + count > limit)
                throw new AiProviderException(imageInput ? 413 : 502, imageInput ? "Ảnh vượt giới hạn 5 MiB." : "Kết quả AI vượt giới hạn cho phép.");
            await output.WriteAsync(buffer.AsMemory(0, count), ct);
        }
        return output.ToArray();
    }

    private static string ImageMimeType(byte[] bytes)
    {
        if (bytes.Length >= 3 && bytes[0] == 255 && bytes[1] == 216 && bytes[2] == 255) return "image/jpeg";
        if (bytes.AsSpan().StartsWith(new byte[] { 137, 80, 78, 71, 13, 10, 26, 10 })) return "image/png";
        if (bytes.Length >= 12 && bytes.AsSpan(0, 4).SequenceEqual("RIFF"u8) && bytes.AsSpan(8, 4).SequenceEqual("WEBP"u8)) return "image/webp";
        throw new AiProviderException(400, "Chọn ảnh JPEG, PNG hoặc WebP.");
    }

    private sealed class TransientRecognitionException(int statusCode) : Exception
    {
        internal int StatusCode { get; } = statusCode;
    }
}
