using System.Net;
using System.Net.Http.Json;
using System.Text.Json;
using ClosetMind.Application.Abstractions;
using ClosetMind.Application.Exceptions;
using ClosetMind.Application.Models;
using ClosetMind.Application.Options;
using ClosetMind.Application.Services;
using ClosetMind.Infrastructure.Llm;
using Microsoft.Extensions.Logging;
using Microsoft.Extensions.Options;

namespace ClosetMind.Infrastructure.Recognition;

public sealed class GeminiGarmentVisionProvider(
    IHttpClientFactory clients,
    IOptions<GeminiOptions> options,
    ILogger<GeminiGarmentVisionProvider> logger) : IGarmentVisionProvider
{
    private const int MaxResponseBytes = 64 * 1024;

    public string Name => "gemini";
    public bool IsConfigured => ApiKeyPool.ParseKeys(options.Value.ApiKey, options.Value.ApiKeys).Count > 0;

    public async Task<GarmentRecognitionResult> RecognizeAsync(string base64Image, string mimeType, CancellationToken ct)
    {
        var settings = options.Value;
        var keys = ApiKeyPool.ParseKeys(settings.ApiKey, settings.ApiKeys);
        var model = !string.IsNullOrWhiteSpace(settings.FastModel) ? settings.FastModel.Trim() : settings.Model.Trim();
        if (keys.Count == 0)
            throw new AiProviderException(503, "Chưa cấu hình Gemini:ApiKey trên API.");

        var key = keys[0];

        var endpoint = $"https://generativelanguage.googleapis.com/v1beta/models/{Uri.EscapeDataString(model)}:generateContent";
        using var request = new HttpRequestMessage(HttpMethod.Post, endpoint);
        request.Headers.Add("x-goog-api-key", key);
        request.Content = JsonContent.Create(new
        {
            contents = new[]
            {
                new
                {
                    role = "user",
                    parts = new object[]
                    {
                        new { text = GarmentRecognitionResult.Prompt },
                        new { inlineData = new { mimeType, data = base64Image } }
                    }
                }
            },
            generationConfig = new
            {
                responseMimeType = "application/json",
                responseJsonSchema = GarmentRecognitionResult.Schema(),
                maxOutputTokens = 2048,
                thinkingConfig = new { thinkingLevel = "LOW" }
            }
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
            var root = document.RootElement;
            if (root.TryGetProperty("promptFeedback", out var feedback) && feedback.TryGetProperty("blockReason", out _))
                throw new FormatException();
            var candidate = root.GetProperty("candidates")[0];
            if (candidate.GetProperty("finishReason").GetString() != "STOP") throw new FormatException();
            var text = string.Concat(candidate.GetProperty("content").GetProperty("parts").EnumerateArray()
                .Where(part => !(part.TryGetProperty("thought", out var thought) && thought.ValueKind == JsonValueKind.True))
                .Select(part => part.GetProperty("text").GetString()));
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
