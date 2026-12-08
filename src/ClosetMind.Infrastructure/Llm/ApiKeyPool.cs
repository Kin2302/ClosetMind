using System.Collections.Concurrent;
using System.Net.Http.Headers;
using ClosetMind.Application.Exceptions;

namespace ClosetMind.Infrastructure.Llm;

public readonly record struct KeyPoolStatus(int TotalKeys, int AvailableKeys, int CooledDownKeys);

/// <summary>
/// Thread-safe round-robin API key pool with per-key cooldown on HTTP 429 / auth errors.
/// </summary>
public sealed class ApiKeyPool(TimeProvider time)
{
    private static readonly char[] Separators = [',', ';', '\r', '\n'];
    private static readonly TimeSpan MinRateLimitCooldown = TimeSpan.FromSeconds(15);
    private static readonly TimeSpan MaxRateLimitCooldown = TimeSpan.FromSeconds(300);
    private static readonly TimeSpan DefaultRateLimitCooldown = TimeSpan.FromSeconds(60);
    private static readonly TimeSpan AuthCooldown = TimeSpan.FromMinutes(5);

    private sealed class ProviderRing
    {
        public int Cursor;
        public readonly ConcurrentDictionary<string, long> CooldownUntilUtcTicks = new(StringComparer.Ordinal);
    }

    private readonly ConcurrentDictionary<string, ProviderRing> _rings = new(StringComparer.OrdinalIgnoreCase);

    public static IReadOnlyList<string> ParseKeys(string? singleKey, string? multiKeys = null, IEnumerable<string>? keyList = null)
    {
        var seen = new HashSet<string>(StringComparer.Ordinal);
        var result = new List<string>();

        void AddDelimited(string? raw)
        {
            if (string.IsNullOrWhiteSpace(raw)) return;
            foreach (var part in raw.Split(Separators, StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries))
            {
                if (part.Length > 0 && seen.Add(part))
                    result.Add(part);
            }
        }

        AddDelimited(singleKey);
        AddDelimited(multiKeys);
        if (keyList is not null)
        {
            foreach (var k in keyList)
                AddDelimited(k);
        }

        return result;
    }

    public IReadOnlyList<string> GetAttemptOrder(string providerName, IReadOnlyList<string> keys)
    {
        if (keys.Count == 0)
            return [];

        var ring = _rings.GetOrAdd(providerName, _ => new ProviderRing());
        var nowTicks = time.GetUtcNow().UtcTicks;
        var start = (int)((uint)Interlocked.Increment(ref ring.Cursor) % (uint)keys.Count);

        var available = new List<string>(keys.Count);
        for (var offset = 0; offset < keys.Count; offset++)
        {
            var key = keys[(start + offset) % keys.Count];
            if (!ring.CooldownUntilUtcTicks.TryGetValue(key, out var untilTicks) || untilTicks <= nowTicks)
                available.Add(key);
        }

        if (available.Count == 0)
        {
            throw new AiProviderException(
                429,
                "Dịch vụ AI đang giới hạn lượt dùng. Vui lòng thử lại sau.",
                isTransient: true);
        }

        return available;
    }

    public void MarkRateLimited(string providerName, string key, TimeSpan? retryAfter = null)
    {
        TimeSpan cooldown;
        if (retryAfter is not { } d)
            cooldown = DefaultRateLimitCooldown;
        else if (d < MinRateLimitCooldown)
            cooldown = MinRateLimitCooldown;
        else if (d > MaxRateLimitCooldown)
            cooldown = MaxRateLimitCooldown;
        else
            cooldown = d;

        SetCooldown(providerName, key, cooldown);
    }

    public void MarkAuthInvalid(string providerName, string key) =>
        SetCooldown(providerName, key, AuthCooldown);

    public KeyPoolStatus GetStatus(string providerName, IReadOnlyList<string> keys)
    {
        if (keys.Count == 0)
            return new KeyPoolStatus(0, 0, 0);

        if (!_rings.TryGetValue(providerName, out var ring))
            return new KeyPoolStatus(keys.Count, keys.Count, 0);

        var nowTicks = time.GetUtcNow().UtcTicks;
        var available = 0;
        foreach (var key in keys)
        {
            if (!ring.CooldownUntilUtcTicks.TryGetValue(key, out var untilTicks) || untilTicks <= nowTicks)
                available++;
        }

        return new KeyPoolStatus(keys.Count, available, keys.Count - available);
    }

    public static TimeSpan? ReadRetryAfter(HttpResponseHeaders headers)
    {
        if (headers.RetryAfter is null) return null;
        if (headers.RetryAfter.Delta is { } delta) return delta;
        if (headers.RetryAfter.Date is { } date)
        {
            var diff = date - DateTimeOffset.UtcNow;
            return diff > TimeSpan.Zero ? diff : TimeSpan.Zero;
        }
        return null;
    }

    private void SetCooldown(string providerName, string key, TimeSpan duration)
    {
        var ring = _rings.GetOrAdd(providerName, _ => new ProviderRing());
        var untilTicks = time.GetUtcNow().Add(duration).UtcTicks;
        ring.CooldownUntilUtcTicks.AddOrUpdate(key, untilTicks, (_, prev) => Math.Max(prev, untilTicks));
    }
}
