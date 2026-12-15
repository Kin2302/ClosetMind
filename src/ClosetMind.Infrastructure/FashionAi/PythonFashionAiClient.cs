using System.Diagnostics;
using System.Net;
using System.Net.Http.Json;
using System.Text.Json;
using ClosetMind.Application.Abstractions;
using ClosetMind.Application.Exceptions;
using ClosetMind.Application.Models;
using ClosetMind.Application.Options;
using ClosetMind.Application.Services;
using Microsoft.Extensions.Logging;
using Microsoft.Extensions.Options;

namespace ClosetMind.Infrastructure.FashionAi;

public sealed class PythonFashionAiClient(
    IHttpClientFactory clients,
    IOptions<FashionAiOptions> options,
    SystemTelemetryTracker telemetry,
    ILogger<PythonFashionAiClient>? logger = null) : IFashionAiClient
{
    private const int MaxEmbedResponseBytes = 32 * 1024;
    private const int MaxRecommendResponseBytes = 512 * 1024;
    private static readonly JsonSerializerOptions Json = new(JsonSerializerDefaults.Web);

    public bool IsConfigured => !string.IsNullOrWhiteSpace(options.Value.BaseUrl);

    public Task<FashionAiEmbedResponse> EmbedGarmentAsync(FashionAiEmbedRequest request, CancellationToken ct = default) =>
        SendWithSingleRetryAsync<FashionAiEmbedRequest, FashionAiEmbedResponse>(
            "/ai/embed-garment",
            request,
            MaxEmbedResponseBytes,
            ct);

    public async Task<FashionAiRecommendResponse> RecommendAsync(FashionAiRecommendRequest request, CancellationToken ct = default)
    {
        var parsed = await SendWithSingleRetryAsync<FashionAiRecommendRequest, FashionAiRecommendResponse>(
            "/ai/recommend",
            request,
            MaxRecommendResponseBytes,
            ct);

        if (string.IsNullOrWhiteSpace(parsed.Status) || string.IsNullOrWhiteSpace(parsed.Mode))
            throw new AiProviderException(502, "Lõi AI trả dữ liệu không hợp lệ. Vui lòng thử lại.");

        return parsed;
    }

    private async Task<TResponse> SendWithSingleRetryAsync<TRequest, TResponse>(
        string path,
        TRequest payload,
        int maxBytes,
        CancellationToken ct)
    {
        var baseUrl = options.Value.BaseUrl.Trim().TrimEnd('/');
        if (string.IsNullOrWhiteSpace(baseUrl))
            throw new AiProviderException(503, "Chưa cấu hình dịch vụ lõi AI thời trang.");

        var timeoutSeconds = Math.Clamp(options.Value.TimeoutSeconds, 1, 120);
        using var overallCts = CancellationTokenSource.CreateLinkedTokenSource(ct);
        overallCts.CancelAfter(TimeSpan.FromSeconds(timeoutSeconds));
        var endpoint = $"{baseUrl}{path}";

        for (var attempt = 1; attempt <= 2; attempt++)
        {
            var start = Stopwatch.GetTimestamp();
            try
            {
                using var message = new HttpRequestMessage(HttpMethod.Post, endpoint)
                {
                    Content = JsonContent.Create(payload, options: Json)
                };
                if (!string.IsNullOrWhiteSpace(options.Value.ApiKey))
                    message.Headers.Add("X-AI-Service-Key", options.Value.ApiKey.Trim());

                using var client = clients.CreateClient("FashionAi");
                using var response = await client.SendAsync(message, HttpCompletionOption.ResponseHeadersRead, overallCts.Token);
                var elapsedMs = Stopwatch.GetElapsedTime(start).TotalMilliseconds;

                if (!response.IsSuccessStatusCode)
                {
                    var code = (int)response.StatusCode;
                    telemetry.RecordProviderAttempt("fashionAi:fashion-core", false, elapsedMs, code);
                    logger?.LogWarning("Fashion AI {Path} returned HTTP {StatusCode} (attempt {Attempt}).", path, code, attempt);

                    if (response.StatusCode is HttpStatusCode.BadRequest or HttpStatusCode.UnprocessableEntity)
                        throw new AiProviderException(400, "Dữ liệu gửi sang lõi AI chưa hợp lệ.");

                    if (response.StatusCode is HttpStatusCode.Unauthorized or HttpStatusCode.Forbidden)
                        throw new AiProviderException(502, "Chưa xác thực được với dịch vụ lõi AI.");

                    if (attempt == 1 && IsTransientStatus(response.StatusCode) && !overallCts.IsCancellationRequested)
                    {
                        await Task.Delay(250, overallCts.Token);
                        continue;
                    }

                    throw new AiProviderException(502, "Dịch vụ lõi AI tạm thời chưa sẵn sàng. Vui lòng thử lại sau.", isTransient: true);
                }

                await using var stream = await response.Content.ReadAsStreamAsync(overallCts.Token);
                var bytes = await TryOnImageHelper.ReadBoundedAsync(stream, maxBytes, 502, overallCts.Token);
                var parsed = JsonSerializer.Deserialize<TResponse>(bytes, Json)
                    ?? throw new JsonException("Null JSON response from Fashion AI.");

                telemetry.RecordProviderAttempt("fashionAi:fashion-core", true, elapsedMs);
                return parsed;
            }
            catch (OperationCanceledException) when (ct.IsCancellationRequested)
            {
                throw;
            }
            catch (AiProviderException)
            {
                throw;
            }
            catch (OperationCanceledException)
            {
                var elapsedMs = Stopwatch.GetElapsedTime(start).TotalMilliseconds;
                telemetry.RecordProviderAttempt("fashionAi:fashion-core", false, elapsedMs, 504);
                throw new AiProviderException(504, "Dịch vụ lõi AI phản hồi quá chậm. Vui lòng thử lại.", isTransient: true);
            }
            catch (Exception error) when (error is HttpRequestException or IOException)
            {
                var elapsedMs = Stopwatch.GetElapsedTime(start).TotalMilliseconds;
                telemetry.RecordProviderAttempt("fashionAi:fashion-core", false, elapsedMs, 502);
                logger?.LogWarning("Fashion AI {Path} transport error on attempt {Attempt}.", path, attempt);

                if (attempt == 1 && !overallCts.IsCancellationRequested)
                {
                    try
                    {
                        await Task.Delay(250, overallCts.Token);
                        continue;
                    }
                    catch (OperationCanceledException) when (!ct.IsCancellationRequested)
                    {
                        throw new AiProviderException(504, "Dịch vụ lõi AI phản hồi quá chậm. Vui lòng thử lại.", isTransient: true);
                    }
                }

                throw new AiProviderException(502, "Dịch vụ lõi AI tạm thời chưa sẵn sàng. Vui lòng thử lại sau.", isTransient: true);
            }
            catch (JsonException)
            {
                var elapsedMs = Stopwatch.GetElapsedTime(start).TotalMilliseconds;
                telemetry.RecordProviderAttempt("fashionAi:fashion-core", false, elapsedMs, 502);
                throw new AiProviderException(502, "Lõi AI trả dữ liệu không hợp lệ. Vui lòng thử lại.");
            }
        }

        throw new AiProviderException(502, "Dịch vụ lõi AI tạm thời chưa sẵn sàng. Vui lòng thử lại sau.", isTransient: true);
    }

    private static bool IsTransientStatus(HttpStatusCode code) =>
        code is HttpStatusCode.TooManyRequests
            or HttpStatusCode.InternalServerError
            or HttpStatusCode.BadGateway
            or HttpStatusCode.ServiceUnavailable
            or HttpStatusCode.GatewayTimeout;
}
