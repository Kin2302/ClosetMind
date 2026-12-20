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

public sealed class GroqLlmChatProvider(
    IHttpClientFactory clients,
    IOptions<GroqOptions> options,
    ApiKeyPool keyPool) : ILlmChatProvider
{
    private const int MaxKeyAttempts = 3;

    public string Name => "groq";
    public bool IsConfigured => ApiKeyPool.ParseKeys(options.Value.ApiKey, options.Value.ApiKeys).Count > 0;
    public int TimeoutSeconds => options.Value.TimeoutSeconds;

    public async Task<string> CompleteJsonAsync(LlmJsonRequest request, CancellationToken ct)
    {
        var settings = options.Value;
        var keys = ApiKeyPool.ParseKeys(settings.ApiKey, settings.ApiKeys);
        if (keys.Count == 0)
            throw new AiProviderException(503, "Chưa cấu hình Groq:ApiKey trên API.");

        var candidateModels = ResolveCandidateModels(settings, request.TaskRole);
        AiProviderException? lastError = null;

        for (var m = 0; m < candidateModels.Length; m++)
        {
            var model = candidateModels[m];
            var hasNextModel = m < candidateModels.Length - 1;
            var payload = BuildPayload(model, request);
            var keyBucket = $"{Name}:{model}";

            IReadOnlyList<string> attemptKeys;
            try
            {
                attemptKeys = keyPool.GetAttemptOrder(keyBucket, keys);
            }
            catch (AiProviderException ex) when (hasNextModel && ex.StatusCode == 429)
            {
                lastError = ex;
                continue;
            }
            var limit = Math.Min(attemptKeys.Count, MaxKeyAttempts);

            for (var i = 0; i < limit; i++)
            {
                var key = attemptKeys[i];
                var hasNextKey = i < limit - 1;

                using var message = new HttpRequestMessage(HttpMethod.Post, "https://api.groq.com/openai/v1/chat/completions")
                {
                    Content = JsonContent.Create(payload)
                };
                message.Headers.Authorization = new AuthenticationHeaderValue("Bearer", key);

                using var client = clients.CreateClient("Groq");
                using var response = await client.SendAsync(message, HttpCompletionOption.ResponseHeadersRead, ct);

                if (response.StatusCode == HttpStatusCode.TooManyRequests)
                {
                    keyPool.MarkRateLimited(keyBucket, key, ApiKeyPool.ReadRetryAfter(response.Headers));
                    if (hasNextKey) continue;
                    lastError = new AiProviderException(429, "Dịch vụ AI đang giới hạn lượt dùng. Vui lòng thử lại sau.", isTransient: true);
                    if (hasNextModel) break;
                    AiProviderException.EnsureSuccessStatusCode(response.StatusCode, false);
                }

                if (response.StatusCode is HttpStatusCode.Unauthorized or HttpStatusCode.Forbidden)
                {
                    keyPool.MarkAuthInvalid(keyBucket, key);
                    if (hasNextKey) continue;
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
                    var content = reply.GetProperty("content").GetString();
                    ct.ThrowIfCancellationRequested();
                    return content ?? "";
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
        }

        throw lastError ?? new AiProviderException(429, "Dịch vụ AI đang giới hạn lượt dùng. Vui lòng thử lại sau.", isTransient: true);
    }

    private static string[] ResolveCandidateModels(GroqOptions settings, LlmTaskRole role)
    {
        var primary = ResolveModel(settings, role);
        var list = new List<string>(1 + (settings.FallbackModels?.Length ?? 0)) { primary };
        if (settings.FallbackModels is { Length: > 0 })
        {
            foreach (var fb in settings.FallbackModels)
            {
                if (string.IsNullOrWhiteSpace(fb)) continue;
                var trimmed = fb.Trim();
                if (!list.Contains(trimmed, StringComparer.OrdinalIgnoreCase))
                    list.Add(trimmed);
            }
        }
        return [.. list];
    }

    private static string ResolveModel(GroqOptions settings, LlmTaskRole role) => role switch
    {
        LlmTaskRole.Fast when !string.IsNullOrWhiteSpace(settings.FastModel) => settings.FastModel.Trim(),
        LlmTaskRole.Critique when !string.IsNullOrWhiteSpace(settings.CritiqueModel) => settings.CritiqueModel.Trim(),
        _ => settings.Model.Trim()
    };

    private static object BuildPayload(string model, LlmJsonRequest request)
    {
        var messages = new[]
        {
            new { role = "system", content = request.SystemPrompt },
            new { role = "user", content = request.UserContent }
        };
        var responseFormat = new
        {
            type = "json_schema",
            json_schema = new
            {
                name = request.SchemaName,
                strict = true,
                schema = request.JsonSchema
            }
        };

        if (model.StartsWith("openai/gpt-oss", StringComparison.OrdinalIgnoreCase))
        {
            var effort = request.ReasoningEffort switch
            {
                LlmReasoningEffort.High => "high",
                LlmReasoningEffort.Medium => "medium",
                _ => "low"
            };
            return new
            {
                model,
                max_completion_tokens = request.MaxOutputTokens,
                reasoning_effort = effort,
                messages,
                response_format = responseFormat
            };
        }

        return new
        {
            model,
            max_completion_tokens = request.MaxOutputTokens,
            messages,
            response_format = responseFormat
        };
    }
}
