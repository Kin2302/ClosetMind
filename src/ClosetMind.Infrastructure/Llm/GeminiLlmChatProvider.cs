using System.Net.Http.Json;
using System.Text.Json;
using ClosetMind.Application.Abstractions;
using ClosetMind.Application.Exceptions;
using ClosetMind.Application.Options;
using ClosetMind.Application.Services;
using Microsoft.Extensions.Options;

namespace ClosetMind.Infrastructure.Llm;

public sealed class GeminiLlmChatProvider(
    IHttpClientFactory clients,
    IOptions<GeminiOptions> options) : ILlmChatProvider
{
    public string Name => "gemini";
    public bool IsConfigured => !string.IsNullOrWhiteSpace(options.Value.ApiKey);
    public int TimeoutSeconds => options.Value.TimeoutSeconds;

    public async Task<string> CompleteJsonAsync(LlmJsonRequest request, CancellationToken ct)
    {
        var settings = options.Value;
        if (string.IsNullOrWhiteSpace(settings.ApiKey))
            throw new AiProviderException(503, "Chưa cấu hình Gemini:ApiKey trên API.");

        var endpoint = $"https://generativelanguage.googleapis.com/v1beta/models/{Uri.EscapeDataString(settings.Model)}:generateContent";
        var payload = new
        {
            systemInstruction = new
            {
                parts = new[] { new { text = request.SystemPrompt } }
            },
            contents = new[]
            {
                new
                {
                    role = "user",
                    parts = new[] { new { text = request.UserContent } }
                }
            },
            generationConfig = new
            {
                responseMimeType = "application/json",
                responseJsonSchema = request.JsonSchema,
                maxOutputTokens = request.MaxOutputTokens,
                thinkingConfig = new { thinkingLevel = "LOW" }
            }
        };

        using var message = new HttpRequestMessage(HttpMethod.Post, endpoint)
        {
            Content = JsonContent.Create(payload)
        };
        message.Headers.Add("x-goog-api-key", settings.ApiKey);
        using var client = clients.CreateClient("Gemini");
        using var response = await client.SendAsync(message, HttpCompletionOption.ResponseHeadersRead, ct);
        AiProviderException.EnsureSuccessStatusCode(response.StatusCode, response.IsSuccessStatusCode);

        try
        {
            await using var stream = await response.Content.ReadAsStreamAsync(ct);
            var bytes = await TryOnImageHelper.ReadBoundedAsync(stream, request.MaxResponseBytes, 502, ct);
            using var document = JsonDocument.Parse(bytes);
            var root = document.RootElement;
            if (root.TryGetProperty("promptFeedback", out var feedback) && feedback.TryGetProperty("blockReason", out _))
                throw new JsonException();
            var candidate = root.GetProperty("candidates")[0];
            if (candidate.GetProperty("finishReason").GetString() != "STOP")
                throw new JsonException();
            var text = string.Concat(candidate.GetProperty("content").GetProperty("parts").EnumerateArray()
                .Where(part => !(part.TryGetProperty("thought", out var thought) && thought.ValueKind == JsonValueKind.True))
                .Select(part => part.GetProperty("text").GetString()));
            ct.ThrowIfCancellationRequested();
            return text;
        }
        catch (Exception error) when (error is JsonException or KeyNotFoundException or InvalidOperationException or IndexOutOfRangeException)
        {
            throw new AiProviderException(502, "AI trả dữ liệu không hợp lệ. Bạn có thể thử lại.");
        }
        catch (IOException)
        {
            throw new AiProviderException(502, "Mất kết nối khi đọc dữ liệu AI. Hãy thử lại.", isTransient: true);
        }
    }
}
