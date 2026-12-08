using System.Net;
using System.Net.Http.Headers;
using System.Net.Http.Json;
using System.Text.Json;
using ClosetMind.Application.Abstractions;
using ClosetMind.Application.Exceptions;
using ClosetMind.Application.Options;
using ClosetMind.Application.Services;
using Microsoft.Extensions.Options;

namespace ClosetMind.Infrastructure.Llm;

/// <summary>
/// Generic OpenAI-compatible Chat Completions provider (NVIDIA NIM, OpenRouter :free, Cloudflare Workers AI, etc.).
/// </summary>
public sealed class OpenAiCompatibleLlmProvider(
    IHttpClientFactory clients,
    IOptions<OpenAiCompatibleOptions> options,
    ApiKeyPool keyPool) : ILlmChatProvider
{
    private const int MaxKeyAttempts = 3;

    public string Name => "openaicompat";
    public int TimeoutSeconds => options.Value.TimeoutSeconds;

    public bool IsConfigured
    {
        get
        {
            var settings = options.Value;
            return !string.IsNullOrWhiteSpace(settings.EndpointUrl) &&
                   !string.IsNullOrWhiteSpace(settings.Model) &&
                   ApiKeyPool.ParseKeys(settings.ApiKey, settings.ApiKeys).Count > 0;
        }
    }

    public async Task<string> CompleteJsonAsync(LlmJsonRequest request, CancellationToken ct)
    {
        var settings = options.Value;
        var keys = ApiKeyPool.ParseKeys(settings.ApiKey, settings.ApiKeys);
        if (string.IsNullOrWhiteSpace(settings.EndpointUrl) || string.IsNullOrWhiteSpace(settings.Model) || keys.Count == 0)
            throw new AiProviderException(503, "Chưa cấu hình OpenAiCompat trên API.");

        var model = ResolveModel(settings, request.TaskRole);
        object responseFormat = settings.UseJsonObjectMode
            ? new { type = "json_object" }
            : new
            {
                type = "json_schema",
                json_schema = new
                {
                    name = request.SchemaName,
                    strict = settings.StrictJsonSchema,
                    schema = request.JsonSchema
                }
            };

        var payload = new
        {
            model,
            max_completion_tokens = request.MaxOutputTokens,
            messages = new[]
            {
                new { role = "system", content = request.SystemPrompt },
                new { role = "user", content = request.UserContent }
            },
            response_format = responseFormat
        };

        var attemptKeys = keyPool.GetAttemptOrder(Name, keys);
        var limit = Math.Min(attemptKeys.Count, MaxKeyAttempts);

        for (var i = 0; i < limit; i++)
        {
            var key = attemptKeys[i];
            var hasNext = i < limit - 1;

            using var message = new HttpRequestMessage(HttpMethod.Post, settings.EndpointUrl)
            {
                Content = JsonContent.Create(payload)
            };
            message.Headers.Authorization = new AuthenticationHeaderValue("Bearer", key);

            using var client = clients.CreateClient("OpenAiCompat");
            using var response = await client.SendAsync(message, HttpCompletionOption.ResponseHeadersRead, ct);

            if (response.StatusCode == HttpStatusCode.TooManyRequests)
            {
                keyPool.MarkRateLimited(Name, key, ApiKeyPool.ReadRetryAfter(response.Headers));
                if (hasNext) continue;
                AiProviderException.EnsureSuccessStatusCode(response.StatusCode, false);
            }

            if (response.StatusCode is HttpStatusCode.Unauthorized or HttpStatusCode.Forbidden)
            {
                keyPool.MarkAuthInvalid(Name, key);
                if (hasNext) continue;
                AiProviderException.EnsureSuccessStatusCode(response.StatusCode, false);
            }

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

                var content = StripMarkdownJsonFence(reply.GetProperty("content").GetString());
                ct.ThrowIfCancellationRequested();
                return content;
            }
            catch (Exception error) when (error is JsonException or KeyNotFoundException or InvalidOperationException or IndexOutOfRangeException)
            {
                throw new AiProviderException(502, "AI trả dữ liệu không hợp lệ. Bạn có thể thử lại.", isTransient: true);
            }
            catch (IOException)
            {
                throw new AiProviderException(502, "Mất kết nối khi đọc dữ liệu AI. Hãy thử lại.", isTransient: true);
            }
        }

        throw new AiProviderException(429, "Dịch vụ AI đang giới hạn lượt dùng. Vui lòng thử lại sau.", isTransient: true);
    }

    private static string ResolveModel(OpenAiCompatibleOptions settings, LlmTaskRole role) => role switch
    {
        LlmTaskRole.Fast when !string.IsNullOrWhiteSpace(settings.FastModel) => settings.FastModel.Trim(),
        LlmTaskRole.Critique when !string.IsNullOrWhiteSpace(settings.CritiqueModel) => settings.CritiqueModel.Trim(),
        _ => settings.Model.Trim()
    };

    private static string StripMarkdownJsonFence(string? raw)
    {
        if (string.IsNullOrWhiteSpace(raw)) return "";
        var cleaned = raw.Trim();
        if (!cleaned.StartsWith("```", StringComparison.Ordinal))
            return cleaned;

        var firstNewline = cleaned.IndexOf('\n');
        if (firstNewline >= 0) cleaned = cleaned[(firstNewline + 1)..];
        var lastFence = cleaned.LastIndexOf("```", StringComparison.Ordinal);
        if (lastFence >= 0) cleaned = cleaned[..lastFence];
        return cleaned.Trim();
    }
}
