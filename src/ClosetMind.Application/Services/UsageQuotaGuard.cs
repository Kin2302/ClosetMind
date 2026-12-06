using System.Collections.Concurrent;
using System.Globalization;
using ClosetMind.Application.Exceptions;
using ClosetMind.Application.Models;
using ClosetMind.Application.Options;
using Microsoft.Extensions.Options;

namespace ClosetMind.Application.Services;

/// <summary>
/// Enforces per-user and global daily quotas for AI/GPU endpoints using UTC day buckets.
/// </summary>
public sealed class UsageQuotaGuard(
    IOptions<RateLimitOptions> options,
    TimeProvider time,
    SystemTelemetryTracker telemetry)
{
    private readonly ConcurrentDictionary<string, int> _counters = new(StringComparer.Ordinal);
    private string _activeDay = "";
    private int _quotaRejectedToday;
    private readonly object _rolloverLock = new();

    public void ConsumeStandard(string? uid)
    {
        var limit = options.Value.StandardDailyPerUser;
        if (limit <= 0) return;

        var day = CurrentDay();
        var key = $"std:{day}:{NormalizeUid(uid)}";
        if (!TryIncrement(key, limit))
        {
            telemetry.RecordQuotaRejected();
            throw new AiProviderException(429, "Bạn đã dùng hết lượt AI trong ngày. Vui lòng thử lại vào ngày mai.");
        }
    }

    public void ConsumeTryOn(string? uid, int units = 1)
    {
        if (units <= 0) return;
        var settings = options.Value;
        var day = CurrentDay();
        var userKey = $"tryon-u:{day}:{NormalizeUid(uid)}";
        var globalKey = $"tryon-g:{day}";

        string? rejectedMessage = null;
        lock (_rolloverLock)
        {
            if (settings.TryOnDailyPerUser > 0)
            {
                var nextUser = _counters.GetValueOrDefault(userKey) + units;
                if (nextUser > settings.TryOnDailyPerUser)
                {
                    _quotaRejectedToday++;
                    rejectedMessage = "Bạn đã dùng hết lượt thử đồ AI trong ngày. Vui lòng thử lại vào ngày mai.";
                }
            }
            if (rejectedMessage is null && settings.TryOnDailyGlobal > 0)
            {
                var nextGlobal = _counters.GetValueOrDefault(globalKey) + units;
                if (nextGlobal > settings.TryOnDailyGlobal)
                {
                    _quotaRejectedToday++;
                    rejectedMessage = "Hệ thống thử đồ AI đang đạt giới hạn trong ngày. Vui lòng thử lại sau.";
                }
            }

            if (rejectedMessage is null)
            {
                if (settings.TryOnDailyPerUser > 0)
                    _counters[userKey] = _counters.GetValueOrDefault(userKey) + units;
                if (settings.TryOnDailyGlobal > 0)
                    _counters[globalKey] = _counters.GetValueOrDefault(globalKey) + units;
            }
        }

        if (rejectedMessage is not null)
        {
            telemetry.RecordQuotaRejected();
            throw new AiProviderException(429, rejectedMessage);
        }
    }

    public UsageQuotaSnapshot GetDailySnapshot()
    {
        var settings = options.Value;
        var day = CurrentDay();
        var utcDate = time.GetUtcNow().UtcDateTime.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture);
        var stdPrefix = $"std:{day}:";
        var tryOnUserPrefix = $"tryon-u:{day}:";
        var tryOnGlobalKey = $"tryon-g:{day}";

        var stdTotal = 0;
        var stdUsers = 0;
        var stdMax = 0;
        var tryOnGlobal = 0;
        var tryOnUsers = 0;
        var tryOnMax = 0;
        var rejectedToday = 0;

        lock (_rolloverLock)
        {
            foreach (var (key, count) in _counters)
            {
                if (key.StartsWith(stdPrefix, StringComparison.Ordinal))
                {
                    stdTotal += count;
                    stdUsers++;
                    if (count > stdMax) stdMax = count;
                }
                else if (key.StartsWith(tryOnUserPrefix, StringComparison.Ordinal))
                {
                    tryOnUsers++;
                    if (count > tryOnMax) tryOnMax = count;
                }
                else if (string.Equals(key, tryOnGlobalKey, StringComparison.Ordinal))
                {
                    tryOnGlobal = count;
                }
            }

            rejectedToday = _quotaRejectedToday;
        }

        return new UsageQuotaSnapshot(
            UtcDate: utcDate,
            StandardTotalRequests: stdTotal,
            StandardActiveUsers: stdUsers,
            StandardMaxUserUsage: stdMax,
            StandardDailyPerUserLimit: settings.StandardDailyPerUser,
            TryOnGlobalUsed: tryOnGlobal,
            TryOnDailyGlobalLimit: settings.TryOnDailyGlobal,
            TryOnActiveUsers: tryOnUsers,
            TryOnMaxUserUsage: tryOnMax,
            TryOnDailyPerUserLimit: settings.TryOnDailyPerUser,
            QuotaRejectedToday: rejectedToday);
    }

    private string CurrentDay()
    {
        var day = time.GetUtcNow().ToString("yyyyMMdd", CultureInfo.InvariantCulture);
        if (string.Equals(_activeDay, day, StringComparison.Ordinal))
            return day;

        lock (_rolloverLock)
        {
            if (!string.Equals(_activeDay, day, StringComparison.Ordinal))
            {
                _counters.Clear();
                _quotaRejectedToday = 0;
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
            if (next > limit)
            {
                _quotaRejectedToday++;
                return false;
            }
            _counters[key] = next;
            return true;
        }
    }

    private static string NormalizeUid(string? uid) =>
        string.IsNullOrWhiteSpace(uid) ? "anonymous" : uid.Trim();
}
