using ClosetMind.Application.Abstractions;
using ClosetMind.Application.Exceptions;
using ClosetMind.Application.Models;
using ClosetMind.Application.Options;
using Microsoft.Extensions.Caching.Memory;
using Microsoft.Extensions.Options;

namespace ClosetMind.Application.Services;

public sealed class TryOnService(
    IEnumerable<ITryOnProvider> providers,
    IMemoryCache cache,
    IOptions<TryOnOptions> options,
    UsageQuotaGuard quota)
{
    public async Task<TryOnResult> TryOnAsync(TryOnCommand command, CancellationToken ct, string? uid = null)
    {
        ct.ThrowIfCancellationRequested();
        var person = await TryOnImageHelper.ReadInputAsync(command.PersonImage, ct);
        var garment = await TryOnImageHelper.ReadInputAsync(command.GarmentImage, ct);
        var input = new TryOnInput(person, garment, command.Category, command.GarmentPhotoType);
        return await TryOnInputAsync(input, ct, uid);
    }

    public async Task<TryOnResult> TryOnInputAsync(TryOnInput input, CancellationToken ct, string? uid = null)
    {
        ct.ThrowIfCancellationRequested();
        var settings = options.Value;
        var byName = providers.ToDictionary(p => p.Name, StringComparer.OrdinalIgnoreCase);
        var ordered = settings.ProviderOrder
            .Where(name => byName.TryGetValue(name, out var p) && p.IsConfigured)
            .Select(name => byName[name])
            .Distinct()
            .ToList();
        if (ordered.Count == 0)
            throw new AiProviderException(503, "Chưa cấu hình dịch vụ thử đồ (Modal/Fal/Fashn) trên API.");

        var cacheKey = TryOnImageHelper.ComputeCacheKey(input);
        if (cache.TryGetValue<GeneratedImage>(cacheKey, out var cached) && cached is not null)
            return new TryOnResult(cached, FromCache: true, Provider: "cache");

        quota.ConsumeTryOn(uid, 1);

        using var overallDeadline = CancellationTokenSource.CreateLinkedTokenSource(ct);
        overallDeadline.CancelAfter(TimeSpan.FromSeconds(settings.TimeoutSeconds));

        for (var i = 0; i < ordered.Count; i++)
        {
            var provider = ordered[i];
            var hasNext = i < ordered.Count - 1;
            using var providerDeadline = CancellationTokenSource.CreateLinkedTokenSource(overallDeadline.Token);
            providerDeadline.CancelAfter(TimeSpan.FromSeconds(provider.TimeoutSeconds));
            try
            {
                var image = await provider.GenerateAsync(input, providerDeadline.Token);
                overallDeadline.Token.ThrowIfCancellationRequested();
                cache.Set(cacheKey, image, new MemoryCacheEntryOptions
                {
                    AbsoluteExpirationRelativeToNow = TimeSpan.FromMinutes(settings.CacheTtlMinutes),
                    Size = Math.Max(1, image.Content.Length)
                });
                return new TryOnResult(image, FromCache: false, Provider: provider.Name);
            }
            catch (Exception error) when (hasNext && !ct.IsCancellationRequested && !overallDeadline.IsCancellationRequested && IsTransient(error))
            {
                continue;
            }
        }

        throw new AiProviderException(503, "Dịch vụ thử đồ hiện không khả dụng. Vui lòng thử lại sau.");
    }

    private static bool IsTransient(Exception error) => error switch
    {
        AiProviderException provider => provider.StatusCode is 429 or 502 or 503 or 504,
        OperationCanceledException => true,
        _ => error.GetType().Name == "HttpRequestException"
    };
}
