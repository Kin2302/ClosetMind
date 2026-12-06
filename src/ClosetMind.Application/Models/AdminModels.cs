namespace ClosetMind.Application.Models;

public sealed record UsageQuotaSnapshot(
    string UtcDate,
    int StandardTotalRequests,
    int StandardActiveUsers,
    int StandardMaxUserUsage,
    int StandardDailyPerUserLimit,
    int TryOnGlobalUsed,
    int TryOnDailyGlobalLimit,
    int TryOnActiveUsers,
    int TryOnMaxUserUsage,
    int TryOnDailyPerUserLimit,
    int QuotaRejectedToday);

public sealed record CapabilityTelemetrySnapshot(
    long TotalRequests,
    long SuccessCount,
    long FailureCount,
    long FallbackCount,
    long CacheHitCount,
    long CacheMissCount,
    double CacheHitRate,
    double AvgLatencyMs,
    double P95LatencyMs);

public sealed record ProviderTelemetryStats(
    long SuccessCount,
    long FailureCount,
    double AvgLatencyMs,
    double P95LatencyMs,
    DateTimeOffset? LastSuccessAtUtc,
    DateTimeOffset? LastFailureAtUtc,
    int? LastFailureCode);

public sealed record HourlyTelemetryBucket(
    int HourUtc,
    int LlmRequests,
    int RecognitionRequests,
    int TryOnRequests,
    int TryOnCacheHits,
    int WeatherRequests,
    int Fallbacks,
    int Errors,
    int RateLimited);

public sealed record TelemetrySnapshot(
    DateTimeOffset StartedAtUtc,
    string CurrentUtcDate,
    IReadOnlyDictionary<string, CapabilityTelemetrySnapshot> Capabilities,
    IReadOnlyDictionary<string, ProviderTelemetryStats> Providers,
    IReadOnlyList<HourlyTelemetryBucket> HourlyUtc,
    int RateLimitRejectedToday);

public sealed record AdminRateLimitSnapshot(
    int StandardPerMinute,
    int TryOnPerMinute,
    int AdminPerMinute,
    int RateLimitRejectedToday);

public sealed record AdminProviderStatus(
    string Group,
    string Name,
    bool IsConfigured,
    int? Priority,
    string Status,
    long SuccessCount,
    long FailureCount,
    double AvgLatencyMs,
    double P95LatencyMs,
    DateTimeOffset? LastSuccessAtUtc,
    DateTimeOffset? LastFailureAtUtc,
    int? LastFailureCode);

public sealed record AdminOverviewResponse(
    string Scope,
    DateTimeOffset GeneratedAtUtc,
    DateTimeOffset StartedAtUtc,
    long UptimeSeconds,
    string Environment,
    bool AuthEnabled,
    UsageQuotaSnapshot DailyQuota,
    AdminRateLimitSnapshot RateLimits,
    IReadOnlyDictionary<string, CapabilityTelemetrySnapshot> Capabilities,
    IReadOnlyList<AdminProviderStatus> Providers,
    IReadOnlyList<HourlyTelemetryBucket> HourlyUtc);
