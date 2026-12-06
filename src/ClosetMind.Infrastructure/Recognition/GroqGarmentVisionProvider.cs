using System.Net;
using System.Net.Http.Headers;
using System.Net.Http.Json;
using System.Text.Json;
using ClosetMind.Application.Abstractions;
using ClosetMind.Application.Exceptions;
using ClosetMind.Application.Models;
using ClosetMind.Application.Options;
using ClosetMind.Application.Services;
using Microsoft.Extensions.Logging;
using Microsoft.Extensions.Options;

namespace ClosetMind.Infrastructure.Recognition;

public sealed class GroqGarmentVisionProvider(
    IHttpClientFactory clients,
    IOptions<GroqOptions> groq,
    IOptions<RecognitionOptions> recognition,
    ILogger<GroqGarmentVisionProvider> logger) : IGarmentVisionProvider
{
    private const int MaxResponseBytes = 64 * 1024;

    public string Name => "groq";
    public bool IsConfigured => !string.IsNullOrWhiteSpace(groq.Value.ApiKey);

    public async Task<GarmentRecognitionResult> RecognizeAsync(string base64Image, string mimeType, CancellationToken ct)
    {
        var key = groq.Value.ApiKey;
        var model = recognition.Value.GroqModel;
        if (string.IsNullOrWhiteSpace(key))
            throw new AiProviderException(503, "Chưa cấu hình Groq:ApiKey trên API.");

        using var request = new HttpRequestMessage(HttpMethod.Post, "https://api.groq.com/openai/v1/chat/completions");
        request.Headers.Authorization = new AuthenticationHeaderValue("Bearer", key);
        request.Content = JsonContent.Create(new
        {
            model,
            messages = new[]
            {
                new
                {
                    role = "user",
                    content = new object[]
                    {
                        new { type = "text", text = GarmentRecognitionResult.Prompt },
                        new { type = "image_url", image_url = new { url = $"data:{mimeType};base64,{base64Image}" } }
                    }
                }
            },
            response_format = new
            {
                type = "json_schema",
                json_schema = new { name = "garment", strict = true, schema = GarmentRecognitionResult.Schema() }
            },
            max_completion_tokens = recognition.Value.GroqMaxCompletionTokens,
            reasoning_effort = "none"
        });

        using var client = clients.CreateClient("Recognition");
        using var response = await client.SendAsync(request, HttpCompletionOption.ResponseHeadersRead, ct);
        ct.ThrowIfCancellationRequested();
        if (!response.IsSuccessStatusCode)
        {
            logger.LogWarning("Garment vision provider {Provider} ({Model}) returned HTTP {StatusCode}.", Name, model, (int)response.StatusCode);
        }
        if (response.StatusCode == HttpStatusCode.TooManyRequests ||
            response.StatusCode is HttpStatusCode.InternalServerError or HttpStatusCode.BadGateway
                or HttpStatusCode.ServiceUnavailable or HttpStatusCode.GatewayTimeout)
            throw new AiProviderException(
                response.StatusCode == HttpStatusCode.TooManyRequests ? 429 : 502,
                response.StatusCode == HttpStatusCode.TooManyRequests
                    ? "Dịch vụ AI đang giới hạn lượt dùng. Bạn có thể nhập tay hoặc thử lại sau."
                    : "Dịch vụ AI chưa sẵn sàng. Bạn có thể nhập tay hoặc thử lại sau.",
                isTransient: true);
        AiProviderException.EnsureSuccessStatusCode(response.StatusCode, response.IsSuccessStatusCode);

        await using var stream = await response.Content.ReadAsStreamAsync(ct);
        var payload = await TryOnImageHelper.ReadBoundedAsync(stream, MaxResponseBytes, 502, ct);
        ct.ThrowIfCancellationRequested();
        try
        {
            using var document = JsonDocument.Parse(payload);
            var choice = document.RootElement.GetProperty("choices")[0];
            if (choice.GetProperty("finish_reason").GetString() != "stop") throw new FormatException();
            var message = choice.GetProperty("message");
            if (message.TryGetProperty("refusal", out var refusal) && refusal.ValueKind != JsonValueKind.Null)
                throw new FormatException();
            var text = message.GetProperty("content").GetString() ?? throw new FormatException();
            var result = GarmentRecognitionResult.Parse(text);
            ct.ThrowIfCancellationRequested();
            return result;
        }
        catch (Exception error) when (error is JsonException or FormatException or InvalidOperationException or KeyNotFoundException or IndexOutOfRangeException)
        {
            throw new AiProviderException(502, "AI chưa trả thông tin hợp lệ. Bạn có thể nhập tay hoặc thử lại.");
        }
    }
}
