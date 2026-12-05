using System.Net.Http.Headers;
using System.Net.Http.Json;
using System.Text.Json;
using ClosetMind.Application.Abstractions;
using ClosetMind.Application.Exceptions;
using ClosetMind.Application.Options;
using ClosetMind.Application.Services;
using Microsoft.Extensions.Options;

namespace ClosetMind.Infrastructure.Llm;

public sealed class GroqLlmChatProvider(
    IHttpClientFactory clients,
    IOptions<GroqOptions> options) : ILlmChatProvider
{
    public string Name => "groq";
    public bool IsConfigured => !string.IsNullOrWhiteSpace(options.Value.ApiKey);
    public int TimeoutSeconds => options.Value.TimeoutSeconds;

    public async Task<string> CompleteJsonAsync(LlmJsonRequest request, CancellationToken ct)
    {
        var settings = options.Value;
        if (string.IsNullOrWhiteSpace(settings.ApiKey))
            throw new AiProviderException(503, "Chưa cấu hình Groq:ApiKey trên API.");

        var payload = new
        {
            model = settings.Model,
            max_completion_tokens = request.MaxOutputTokens,
            reasoning_effort = "low",
            messages = new[]
            {
                new { role = "system", content = request.SystemPrompt },
                new { role = "user", content = request.UserContent }
            },
            response_format = new
            {
                type = "json_schema",
                json_schema = new
                {
                    name = request.SchemaName,
                    strict = true,
                    schema = request.JsonSchema
                }
            }
        };

        using var message = new HttpRequestMessage(HttpMethod.Post, "https://api.groq.com/openai/v1/chat/completions")
        {
            Content = JsonContent.Create(payload)
        };
        message.Headers.Authorization = new AuthenticationHeaderValue("Bearer", settings.ApiKey);
        using var client = clients.CreateClient("Groq");
        using var response = await client.SendAsync(message, HttpCompletionOption.ResponseHeadersRead, ct);
        AiProviderException.EnsureSuccessStatusCode(response.StatusCode, response.IsSuccessStatusCode);

        try
        {
            await using var stream = await response.Content.ReadAsStreamAsync(ct);
            var bytes = await TryOnImageHelper.ReadBoundedAsync(stream, request.MaxResponseBytes, 502, ct);
            using var envelope = JsonDocument.Parse(bytes);
            var choice = envelope.RootElement.GetProperty("choices")[0];
            if (choice.TryGetProperty("finish_reason", out var finish) &&
                finish.ValueKind == JsonValueKind.String &&
                finish.GetString() != "stop")
                throw new JsonException();
            var reply = choice.GetProperty("message");
            if (reply.TryGetProperty("refusal", out var refusal) && refusal.ValueKind != JsonValueKind.Null)
                throw new JsonException();
            var content = reply.GetProperty("content").GetString();
            ct.ThrowIfCancellationRequested();
            return content ?? "";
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
