using System.Diagnostics;
using ClosetMind.Application.Abstractions;
using ClosetMind.Application.Exceptions;
using ClosetMind.Application.Models;
using ClosetMind.Application.Options;
using Microsoft.Extensions.Options;

namespace ClosetMind.Application.Services;

public sealed class GarmentRecognitionService(
    IEnumerable<IGarmentVisionProvider> providers,
    IOptions<RecognitionOptions> recognition,
    SystemTelemetryTracker telemetry)
{
    private const int MaxImageBytes = 5 * 1024 * 1024;

    public async Task<GarmentRecognitionResult> RecognizeAsync(ImageUploadInput image, CancellationToken ct)
    {
        using var deadline = CancellationTokenSource.CreateLinkedTokenSource(ct);
        deadline.CancelAfter(TimeSpan.FromSeconds(recognition.Value.TimeoutSeconds));
        var token = deadline.Token;

        if (image.Length is <= 0 or > MaxImageBytes)
            throw new AiProviderException(image.Length > MaxImageBytes ? 413 : 400, "Chọn một ảnh JPEG/PNG/WebP tối đa 5 MiB.");
        await using var input = image.Content;
        var bytes = await TryOnImageHelper.ReadBoundedAsync(input, MaxImageBytes, 413, token);
        var mime = ImageMimeType(bytes);
        TryOnImageHelper.ValidateImageDimensions(bytes, mime);
        var base64 = Convert.ToBase64String(bytes);

        var byName = providers.ToDictionary(p => p.Name, StringComparer.OrdinalIgnoreCase);
        var ordered = recognition.Value.ProviderOrder
            .Distinct(StringComparer.OrdinalIgnoreCase)
            .Where(byName.ContainsKey)
            .Select(name => byName[name])
            .ToList();
        if (ordered.Count == 0)
            throw new AiProviderException(503, "Chưa đăng ký đủ provider nhận diện ảnh.");

        var primary = ordered[0];
        var fallback = ordered.Count > 1 ? ordered[1] : null;

        var totalStart = Stopwatch.GetTimestamp();
        var primaryStart = Stopwatch.GetTimestamp();
        try
        {
            var result = await RunAttemptAsync(primary, base64, mime, token);
            telemetry.RecordProviderAttempt($"vision:{primary.Name}", true, Stopwatch.GetElapsedTime(primaryStart).TotalMilliseconds);
            telemetry.RecordCapabilityOutcome("recognition", true, Stopwatch.GetElapsedTime(totalStart).TotalMilliseconds, usedFallback: false);
            return result;
        }
        catch (Exception error) when (fallback is not null && !ct.IsCancellationRequested && !token.IsCancellationRequested && IsTransientFallbackTrigger(error))
        {
            telemetry.RecordProviderAttempt(
                $"vision:{primary.Name}",
                false,
                Stopwatch.GetElapsedTime(primaryStart).TotalMilliseconds,
                SystemTelemetryTracker.ExtractSafeStatusCode(error));
        }
        catch (Exception error)
        {
            if (!ct.IsCancellationRequested)
            {
                telemetry.RecordProviderAttempt(
                    $"vision:{primary.Name}",
                    false,
                    Stopwatch.GetElapsedTime(primaryStart).TotalMilliseconds,
                    SystemTelemetryTracker.ExtractSafeStatusCode(error));
                telemetry.RecordCapabilityOutcome("recognition", false, Stopwatch.GetElapsedTime(totalStart).TotalMilliseconds, usedFallback: false);
            }
            throw;
        }

        // Tối đa một lần chuyển; lỗi cấu hình/JSON/từ chối không đi qua đây.
        token.ThrowIfCancellationRequested();
        var fallbackStart = Stopwatch.GetTimestamp();
        try
        {
            var result = await RunAttemptAsync(fallback!, base64, mime, token);
            telemetry.RecordProviderAttempt($"vision:{fallback.Name}", true, Stopwatch.GetElapsedTime(fallbackStart).TotalMilliseconds);
            telemetry.RecordCapabilityOutcome("recognition", true, Stopwatch.GetElapsedTime(totalStart).TotalMilliseconds, usedFallback: true);
            return result;
        }
        catch (Exception error)
        {
            if (!ct.IsCancellationRequested)
            {
                telemetry.RecordProviderAttempt(
                    $"vision:{fallback.Name}",
                    false,
                    Stopwatch.GetElapsedTime(fallbackStart).TotalMilliseconds,
                    SystemTelemetryTracker.ExtractSafeStatusCode(error));
                telemetry.RecordCapabilityOutcome("recognition", false, Stopwatch.GetElapsedTime(totalStart).TotalMilliseconds, usedFallback: true);
            }

            if (error is AiProviderException providerError && providerError.IsTransient)
            {
                throw new AiProviderException(providerError.StatusCode, providerError.StatusCode == 429
                    ? "Dịch vụ AI đang giới hạn lượt dùng. Bạn có thể nhập tay hoặc thử lại sau."
                    : "Dịch vụ AI chưa sẵn sàng. Bạn có thể nhập tay hoặc thử lại sau.");
            }
            if (error is IOException)
            {
                throw new AiProviderException(502, "Mất kết nối khi đọc kết quả AI. Bạn có thể nhập tay hoặc thử lại.");
            }
            throw;
        }
    }

    private static bool IsTransientFallbackTrigger(Exception error) => error switch
    {
        AiProviderException provider => provider.IsTransient,
        HttpRequestException => true,
        IOException => true,
        OperationCanceledException => true,
        _ => false
    };

    private async Task<GarmentRecognitionResult> RunAttemptAsync(
        IGarmentVisionProvider provider,
        string base64,
        string mime,
        CancellationToken ct)
    {
        using var attempt = CancellationTokenSource.CreateLinkedTokenSource(ct);
        attempt.CancelAfter(TimeSpan.FromSeconds(recognition.Value.ProviderTimeoutSeconds));
        return await provider.RecognizeAsync(base64, mime, attempt.Token);
    }

    private static string ImageMimeType(byte[] bytes)
    {
        if (bytes.Length >= 3 && bytes[0] == 255 && bytes[1] == 216 && bytes[2] == 255) return "image/jpeg";
        if (bytes.AsSpan().StartsWith(new byte[] { 137, 80, 78, 71, 13, 10, 26, 10 })) return "image/png";
        if (bytes.Length >= 12 && bytes.AsSpan(0, 4).SequenceEqual("RIFF"u8) && bytes.AsSpan(8, 4).SequenceEqual("WEBP"u8)) return "image/webp";
        throw new AiProviderException(400, "Chọn ảnh JPEG, PNG hoặc WebP.");
    }
}
