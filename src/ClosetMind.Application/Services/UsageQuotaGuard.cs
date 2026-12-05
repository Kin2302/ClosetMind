using System.Collections.Concurrent;
using ClosetMind.Application.Exceptions;
using ClosetMind.Application.Options;
using Microsoft.Extensions.Options;

namespace ClosetMind.Application.Services;

/// <summary>
/// Enforces per-user and global daily quotas for AI/GPU endpoints using UTC day buckets.
/// </summary>
public sealed class UsageQuotaGuard(IOptions<RateLimitOptions> options, TimeProvider time)
{
    private readonly ConcurrentDictionary<string, int> _counters = new(StringComparer.Ordinal);
    private string _activeDay = "";
    private readonly object _rolloverLock = new();

    public void ConsumeStandard(string? uid)
    {
        var limit = options.Value.StandardDailyPerUser;
        if (limit <= 0) return;

        var day = CurrentDay();
        var key = $"std:{day}:{NormalizeUid(uid)}";
        if (!TryIncrement(key, limit))
            throw new AiProviderException(429, "Bạn đã dùng hết lượt AI trong ngày. Vui lòng thử lại vào ngày mai.");
    }

    public void ConsumeTryOn(string? uid, int units = 1)
    {
        if (units <= 0) return;
        var settings = options.Value;
        var day = CurrentDay();
        var userKey = $"tryon-u:{day}:{NormalizeUid(uid)}";
        var globalKey = $"tryon-g:{day}";

        lock (_rolloverLock)
        {
            if (settings.TryOnDailyPerUser > 0)
            {
                var nextUser = _counters.GetValueOrDefault(userKey) + units;
                if (nextUser > settings.TryOnDailyPerUser)
                    throw new AiProviderException(429, "Bạn đã dùng hết lượt thử đồ AI trong ngày. Vui lòng thử lại vào ngày mai.");
            }
            if (settings.TryOnDailyGlobal > 0)
            {
                var nextGlobal = _counters.GetValueOrDefault(globalKey) + units;
                if (nextGlobal > settings.TryOnDailyGlobal)
                    throw new AiProviderException(429, "Hệ thống thử đồ AI đang đạt giới hạn trong ngày. Vui lòng thử lại sau.");
            }

            if (settings.TryOnDailyPerUser > 0)
                _counters[userKey] = _counters.GetValueOrDefault(userKey) + units;
            if (settings.TryOnDailyGlobal > 0)
                _counters[globalKey] = _counters.GetValueOrDefault(globalKey) + units;
        }
    }

    private string CurrentDay()
    {
        var day = time.GetUtcNow().ToString("yyyyMMdd");
        if (string.Equals(_activeDay, day, StringComparison.Ordinal))
            return day;

        lock (_rolloverLock)
        {
            if (!string.Equals(_activeDay, day, StringComparison.Ordinal))
            {
                _counters.Clear();
                _activeDay = day;
            }
        }
        return day;
    }

    private bool TryIncrement(string key, int limit)
    {
        lock (_rolloverLock)
        {
            var next = _counters.GetValueOrDefault(key) + 1;
            if (next > limit) return false;
            _counters[key] = next;
            return true;
        }
    }

    private static string NormalizeUid(string? uid) =>
        string.IsNullOrWhiteSpace(uid) ? "anonymous" : uid.Trim();
}
