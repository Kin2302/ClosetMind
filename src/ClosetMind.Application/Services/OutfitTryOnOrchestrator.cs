using System.Diagnostics;
using ClosetMind.Application.Abstractions;
using ClosetMind.Application.Exceptions;
using ClosetMind.Application.Models;
using ClosetMind.Application.Options;
using Microsoft.Extensions.Caching.Memory;
using Microsoft.Extensions.Options;

namespace ClosetMind.Application.Services;

public sealed class OutfitTryOnOrchestrator(
    TryOnService tryOnService,
    IOmniTryProvider omniTryProvider,
    IMemoryCache cache,
    IOptions<TryOnOptions> options,
    UsageQuotaGuard quota,
    SystemTelemetryTracker telemetry)
{
    private static readonly Dictionary<string, int> StageOrder = new(StringComparer.Ordinal)
    {
        ["one-pieces"] = 0,
        ["tops"] = 1,
        ["bottoms"] = 2,
        ["outerwear"] = 3,
        ["shoes"] = 4,
        ["accessory"] = 5
    };

    public async Task<OutfitTryOnResult> TryOnOutfitAsync(OutfitTryOnCommand command, CancellationToken ct, string? uid = null)
    {
        ct.ThrowIfCancellationRequested();
        List<(GeneratedImage Garment, string Category, string PhotoType, int OriginalIndex)> items;
        GeneratedImage currentImage;
        try
        {
            items = await ValidateAndReadItemsAsync(command, ct);
            currentImage = await TryOnImageHelper.ReadInputAsync(command.PersonImage, ct);
        }
        finally
        {
            await command.PersonImage.Content.DisposeAsync();
            foreach (var garmentInput in command.GarmentImages)
                await garmentInput.Content.DisposeAsync();
        }

        using var overallDeadline = CancellationTokenSource.CreateLinkedTokenSource(ct);
        overallDeadline.CancelAfter(TimeSpan.FromSeconds(options.Value.TimeoutSeconds));

        var executedStages = new List<string>(items.Count);
        var hits = 0;
        var misses = 0;
        var clothingSucceeded = false;
        string? partialReason = null;

        foreach (var item in items)
        {
            overallDeadline.Token.ThrowIfCancellationRequested();
            if (IsAccessoryStage(item.Category))
            {
                var input = new TryOnInput(currentImage, item.Garment, item.Category, item.PhotoType);
                var cacheKey = TryOnImageHelper.ComputeCacheKey(input, uid, prefix: "omni:");
                if (cache.TryGetValue<GeneratedImage>(cacheKey, out var cached) && cached is not null)
                {
                    telemetry.RecordCapabilityOutcome("tryOn", true, 0, cacheHit: true);
                    currentImage = cached;
                    executedStages.Add(item.Category);
                    hits++;
                    continue;
                }

                if (!omniTryProvider.IsConfigured)
                {
                    if (clothingSucceeded)
                    {
                        partialReason = "accessories-skipped";
                        break;
                    }
                    throw new AiProviderException(503, "Chưa cấu hình dịch vụ thử giày/phụ kiện (OmniTry) trên API.");
                }

                quota.ConsumeTryOn(uid, 1);

                using var stageDeadline = CancellationTokenSource.CreateLinkedTokenSource(overallDeadline.Token);
                stageDeadline.CancelAfter(TimeSpan.FromSeconds(omniTryProvider.TimeoutSeconds));
                var attemptStart = Stopwatch.GetTimestamp();
                try
                {
                    var generated = await omniTryProvider.GenerateAsync(input, stageDeadline.Token);
                    overallDeadline.Token.ThrowIfCancellationRequested();
                    var elapsedMs = Stopwatch.GetElapsedTime(attemptStart).TotalMilliseconds;
                    telemetry.RecordProviderAttempt("tryon:omnitry", true, elapsedMs);
                    telemetry.RecordCapabilityOutcome("tryOn", true, elapsedMs, cacheHit: false);
                    cache.Set(cacheKey, generated, new MemoryCacheEntryOptions
                    {
                        AbsoluteExpirationRelativeToNow = TimeSpan.FromMinutes(options.Value.CacheTtlMinutes),
                        Size = Math.Max(1, generated.Content.Length)
                    });
                    currentImage = generated;
                    executedStages.Add(item.Category);
                    misses++;
                }
                catch (Exception error)
                {
                    if (!ct.IsCancellationRequested)
                    {
                        var elapsedMs = Stopwatch.GetElapsedTime(attemptStart).TotalMilliseconds;
                        telemetry.RecordProviderAttempt(
                            "tryon:omnitry",
                            false,
                            elapsedMs,
                            SystemTelemetryTracker.ExtractSafeStatusCode(error));
                        telemetry.RecordCapabilityOutcome("tryOn", false, elapsedMs, cacheHit: false);
                    }

                    if (clothingSucceeded && !ct.IsCancellationRequested && !overallDeadline.IsCancellationRequested && IsAccessorySkippable(error))
                    {
                        partialReason = "accessories-skipped";
                        break;
                    }
                    throw;
                }
            }
            else
            {
                var providerCategory = item.Category == "outerwear" ? "tops" : item.Category;
                var input = new TryOnInput(currentImage, item.Garment, providerCategory, item.PhotoType);
                var result = await tryOnService.TryOnInputAsync(input, overallDeadline.Token, uid);
                currentImage = result.Image;
                executedStages.Add(item.Category);
                clothingSucceeded = true;
                if (result.FromCache) hits++;
                else misses++;
            }
        }

        var cacheStatus = (hits, misses) switch
        {
            ( > 0, 0) => "HIT",
            ( > 0, > 0) => "PARTIAL",
            _ => "MISS"
        };
        return new OutfitTryOnResult(currentImage, cacheStatus, string.Join(">", executedStages), partialReason);
    }

    private static async Task<List<(GeneratedImage Garment, string Category, string PhotoType, int OriginalIndex)>> ValidateAndReadItemsAsync(
        OutfitTryOnCommand command, CancellationToken ct)
    {
        if (command.GarmentImages.Count is < 1 or > 4)
            throw new AiProviderException(400, "Thử đồ theo bộ cần từ 1 đến 4 món đồ.");
        if (command.Categories.Count != command.GarmentImages.Count)
            throw new AiProviderException(400, "Số lượng danh mục không khớp với số ảnh món đồ.");
        if (command.GarmentPhotoTypes is { Count: > 0 } types && types.Count != command.GarmentImages.Count)
            throw new AiProviderException(400, "Số lượng kiểu ảnh món đồ không khớp.");

        var counts = new Dictionary<string, int>(StringComparer.Ordinal);
        var parsed = new List<(GeneratedImage Garment, string Category, string PhotoType, int OriginalIndex)>(command.GarmentImages.Count);
        for (var i = 0; i < command.GarmentImages.Count; i++)
        {
            var category = command.Categories[i]?.Trim() ?? "";
            if (!StageOrder.ContainsKey(category))
                throw new AiProviderException(400, "Danh mục món đồ thử không hợp lệ.");
            var photoType = command.GarmentPhotoTypes is { Count: > 0 } photoTypes
                ? (photoTypes[i]?.Trim() ?? "flat-lay")
                : "flat-lay";
            if (photoType is not ("model" or "flat-lay"))
                throw new AiProviderException(400, "Kiểu ảnh món đồ phải là model hoặc flat-lay.");

            counts[category] = counts.GetValueOrDefault(category) + 1;
            var garment = await TryOnImageHelper.ReadInputAsync(command.GarmentImages[i], ct);
            parsed.Add((garment, category, photoType, i));
        }

        if (counts.GetValueOrDefault("tops") > 1 ||
            counts.GetValueOrDefault("outerwear") > 1 ||
            counts.GetValueOrDefault("bottoms") > 1 ||
            counts.GetValueOrDefault("one-pieces") > 1 ||
            counts.GetValueOrDefault("shoes") > 1 ||
            counts.GetValueOrDefault("accessory") > 2)
            throw new AiProviderException(400, "Mỗi vị trí trên người chỉ chọn 1 món (tối đa 2 phụ kiện).");

        if (counts.GetValueOrDefault("one-pieces") > 0 &&
            (counts.GetValueOrDefault("tops") > 0 || counts.GetValueOrDefault("bottoms") > 0))
            throw new AiProviderException(400, "Váy liền không thể kết hợp cùng áo hoặc quần/chân váy.");

        return parsed
            .OrderBy(x => StageOrder[x.Category])
            .ThenBy(x => x.OriginalIndex)
            .ToList();
    }

    private static bool IsAccessoryStage(string category) => category is "shoes" or "accessory";

    private static bool IsAccessorySkippable(Exception error) => error switch
    {
        AiProviderException provider => provider.StatusCode is 429 or 502 or 503 or 504,
        OperationCanceledException => true,
        _ => error.GetType().Name == "HttpRequestException"
    };
}
