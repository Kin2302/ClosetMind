using System.Net;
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
    IOptions<GeminiOptions> options,
    ApiKeyPool keyPool) : ILlmChatProvider
{
    private const int MaxKeyAttempts = 3;

    public string Name => "gemini";
    public bool IsConfigured => ApiKeyPool.ParseKeys(options.Value.ApiKey, options.Value.ApiKeys).Count > 0;
    public int TimeoutSeconds => options.Value.TimeoutSeconds;

    public async Task<string> CompleteJsonAsync(LlmJsonRequest request, CancellationToken ct)
    {
        var settings = options.Value;
        var keys = ApiKeyPool.ParseKeys(settings.ApiKey, settings.ApiKeys);
        if (keys.Count == 0)
            throw new AiProviderException(503, "Chưa cấu hình Gemini:ApiKey trên API.");

        var candidateModels = ResolveCandidateModels(settings, request.TaskRole);
        var modelBudgetSeconds = Math.Clamp((int)(settings.TimeoutSeconds * 0.45), 10, 18);

        for (var m = 0; m < candidateModels.Length; m++)
        {
            var model = candidateModels[m];
            var hasNextModel = m < candidateModels.Length - 1;
            var thinkingLevel = ResolveThinkingLevel(model, request.ReasoningEffort);
            var endpoint = $"https://generativelanguage.googleapis.com/v1beta/models/{Uri.EscapeDataString(model)}:generateContent";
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
                    thinkingConfig = new { thinkingLevel }
                }
            };

            using var modelCts = hasNextModel
                ? CancellationTokenSource.CreateLinkedTokenSource(ct)
                : null;
            modelCts?.CancelAfter(TimeSpan.FromSeconds(modelBudgetSeconds));
            var attemptCt = modelCts?.Token ?? ct;

            var attemptKeys = keyPool.GetAttemptOrder(Name, keys);
            var limit = Math.Min(attemptKeys.Count, MaxKeyAttempts);

            for (var i = 0; i < limit; i++)
            {
                var key = attemptKeys[i];
                var hasNextKey = i < limit - 1;

                using var message = new HttpRequestMessage(HttpMethod.Post, endpoint)
                {
                    Content = JsonContent.Create(payload)
                };
                message.Headers.Add("x-goog-api-key", key);

                HttpResponseMessage response;
                try
                {
                    using var client = clients.CreateClient("Gemini");
                    response = await client.SendAsync(message, HttpCompletionOption.ResponseHeadersRead, attemptCt);
                }
                catch (OperationCanceledException) when (modelCts is { IsCancellationRequested: true } && !ct.IsCancellationRequested && hasNextModel)
                {
                    break;
                }
                catch (IOException) when (hasNextModel && !ct.IsCancellationRequested)
                {
                    break;
                }

                using (response)
                {
                    if (response.StatusCode == HttpStatusCode.TooManyRequests)
                    {
                        keyPool.MarkRateLimited(Name, key, ApiKeyPool.ReadRetryAfter(response.Headers));
                        if (hasNextKey) continue;
                        AiProviderException.EnsureSuccessStatusCode(response.StatusCode, false);
                    }

                    if (response.StatusCode is HttpStatusCode.Unauthorized or HttpStatusCode.Forbidden)
                    {
                        keyPool.MarkAuthInvalid(Name, key);
                        if (hasNextKey) continue;
                        AiProviderException.EnsureSuccessStatusCode(response.StatusCode, false);
                    }

                    if (hasNextModel &&
                        response.StatusCode is HttpStatusCode.ServiceUnavailable or HttpStatusCode.GatewayTimeout or HttpStatusCode.NotFound)
                    {
                        break;
                    }

                    AiProviderException.EnsureSuccessStatusCode(response.StatusCode, response.IsSuccessStatusCode);

                    try
                    {
                        await using var stream = await response.Content.ReadAsStreamAsync(attemptCt);
                        var bytes = await TryOnImageHelper.ReadBoundedAsync(stream, request.MaxResponseBytes, 502, attemptCt);
                        using var document = JsonDocument.Parse(bytes);
                        var root = document.RootElement;
                        if (root.TryGetProperty("promptFeedback", out var feedback) && feedback.TryGetProperty("blockReason", out _))
                            throw new JsonException();
                        var candidate = root.GetProperty("candidates")[0];
                        var finishReason = candidate.GetProperty("finishReason").GetString();
                        if (finishReason == "MAX_TOKENS" && hasNextModel && !ct.IsCancellationRequested)
                            break;
                        if (finishReason != "STOP")
                            throw new JsonException();
                        var text = string.Concat(candidate.GetProperty("content").GetProperty("parts").EnumerateArray()
                            .Where(part => !(part.TryGetProperty("thought", out var thought) && thought.ValueKind == JsonValueKind.True))
                            .Select(part => part.GetProperty("text").GetString()));
                        ct.ThrowIfCancellationRequested();
                        return text;
                    }
                    catch (OperationCanceledException) when (modelCts is { IsCancellationRequested: true } && !ct.IsCancellationRequested && hasNextModel)
                    {
                        break;
                    }
                    catch (Exception error) when (error is JsonException or KeyNotFoundException or InvalidOperationException or IndexOutOfRangeException)
                    {
                        throw new AiProviderException(502, "AI trả dữ liệu không hợp lệ. Bạn có thể thử lại.", isTransient: true);
                    }
                    catch (IOException)
                    {
                        if (hasNextModel && !ct.IsCancellationRequested)
                            break;
                        throw new AiProviderException(502, "Mất kết nối khi đọc dữ liệu AI. Hãy thử lại.", isTransient: true);
                    }
                }
            }
        }

        throw new AiProviderException(429, "Dịch vụ AI đang giới hạn lượt dùng. Vui lòng thử lại sau.", isTransient: true);
    }

    private static string ResolveThinkingLevel(string model, LlmReasoningEffort effort)
    {
        if (model.Contains("flash-lite", StringComparison.OrdinalIgnoreCase))
            return "LOW";

        return effort == LlmReasoningEffort.High ? "MEDIUM" : "LOW";
    }

    private static string[] ResolveCandidateModels(GeminiOptions settings, LlmTaskRole role)
    {
        IEnumerable<string?> raw = role switch
        {
            LlmTaskRole.Fast => [settings.FastModel, settings.Model],
            LlmTaskRole.Critique => [settings.CritiqueModel, settings.Model, settings.FastModel],
            _ => [settings.Model, settings.FastModel]
        };

        return raw
            .Concat(settings.FallbackModels ?? [])
            .Where(m => !string.IsNullOrWhiteSpace(m))
            .Select(m => m!.Trim())
            .Distinct(StringComparer.OrdinalIgnoreCase)
            .ToArray();
    }
}
