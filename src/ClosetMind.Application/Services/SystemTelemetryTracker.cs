using System.Globalization;
using ClosetMind.Application.Exceptions;
using ClosetMind.Application.Models;

namespace ClosetMind.Application.Services;

/// <summary>
/// Tracks in-memory per-instance AI/provider telemetry and 24-hour UTC buckets.
/// </summary>
public sealed class SystemTelemetryTracker(TimeProvider time)
{
    private static readonly string[] StandardCapabilities = ["llm", "recognition", "tryOn", "weather"];

    private readonly object _sync = new();
    private readonly DateTimeOffset _startedAtUtc = time.GetUtcNow();
    private readonly Dictionary<string, CapabilityState> _capabilities = new(StringComparer.Ordinal)
    {
        ["llm"] = new(),
        ["recognition"] = new(),
        ["tryOn"] = new(),
        ["weather"] = new()
    };
    private readonly Dictionary<string, ProviderState> _providers = new(StringComparer.Ordinal);
    private readonly HourlyState[] _hourly = Enumerable.Range(0, 24).Select(_ => new HourlyState()).ToArray();
    private string _activeUtcDate = FormatDate(time.GetUtcNow());
    private int _rateLimitRejectedToday;

    public void RecordProviderAttempt(string providerKey, bool success, double latencyMs, int? failureStatusCode = null)
    {
        if (string.IsNullOrWhiteSpace(providerKey)) return;
        var now = time.GetUtcNow();
        var clampedMs = Math.Max(0, latencyMs);

        lock (_sync)
        {
            EnsureCurrentUtcDay(now);
            if (!_providers.TryGetValue(providerKey, out var state))
            {
                state = new ProviderState();
                _providers[providerKey] = state;
            }

            state.Latencies.Add(clampedMs);
            if (success)
            {
                state.SuccessCount++;
                state.LastSuccessAtUtc = now;
            }
            else
            {
                state.FailureCount++;
                state.LastFailureAtUtc = now;
                state.LastFailureCode = failureStatusCode ?? 500;
            }
        }
    }

    public void RecordCapabilityOutcome(
        string capability,
        bool success,
        double latencyMs,
        bool cacheHit = false,
        bool usedFallback = false)
    {
        if (string.IsNullOrWhiteSpace(capability)) return;
        var now = time.GetUtcNow();
        var clampedMs = Math.Max(0, latencyMs);
        var hour = now.UtcDateTime.Hour;

        lock (_sync)
        {
            EnsureCurrentUtcDay(now);
            if (!_capabilities.TryGetValue(capability, out var state))
            {
                state = new CapabilityState();
                _capabilities[capability] = state;
            }

            state.TotalRequests++;
            if (success) state.SuccessCount++;
            else state.FailureCount++;

            if (usedFallback) state.FallbackCount++;

            if (cacheHit)
                state.CacheHitCount++;
            else if (capability is "tryOn" or "weather")
                state.CacheMissCount++;

            state.Latencies.Add(clampedMs);

            var bucket = _hourly[hour];
            switch (capability)
            {
                case "llm":
                    bucket.LlmRequests++;
                    break;
                case "recognition":
                    bucket.RecognitionRequests++;
                    break;
                case "tryOn":
                    bucket.TryOnRequests++;
                    if (cacheHit) bucket.TryOnCacheHits++;
                    break;
                case "weather":
                    bucket.WeatherRequests++;
                    break;
            }

            if (usedFallback) bucket.Fallbacks++;
            if (!success) bucket.Errors++;
        }
    }

    public void RecordRateLimitRejected()
    {
        var now = time.GetUtcNow();
        var hour = now.UtcDateTime.Hour;

        lock (_sync)
        {
            EnsureCurrentUtcDay(now);
            _rateLimitRejectedToday++;
            _hourly[hour].RateLimited++;
        }
    }

    public void RecordQuotaRejected()
    {
        var now = time.GetUtcNow();
        var hour = now.UtcDateTime.Hour;

        lock (_sync)
        {
            EnsureCurrentUtcDay(now);
            _hourly[hour].RateLimited++;
        }
    }

    public TelemetrySnapshot GetSnapshot()
    {
        var now = time.GetUtcNow();

        lock (_sync)
        {
            EnsureCurrentUtcDay(now);

            var capabilities = new Dictionary<string, CapabilityTelemetrySnapshot>(StandardCapabilities.Length, StringComparer.Ordinal);
            foreach (var name in StandardCapabilities)
            {
                var state = _capabilities[name];
                var totalCacheOps = state.CacheHitCount + state.CacheMissCount;
                var cacheHitRate = totalCacheOps > 0
                    ? Math.Round((double)state.CacheHitCount / totalCacheOps, 4)
                    : 0d;
                var (avg, p95) = state.Latencies.ComputeStats();

                capabilities[name] = new CapabilityTelemetrySnapshot(
                    TotalRequests: state.TotalRequests,
                    SuccessCount: state.SuccessCount,
                    FailureCount: state.FailureCount,
                    FallbackCount: state.FallbackCount,
                    CacheHitCount: state.CacheHitCount,
                    CacheMissCount: state.CacheMissCount,
                    CacheHitRate: cacheHitRate,
                    AvgLatencyMs: avg,
                    P95LatencyMs: p95);
            }

            var providers = new Dictionary<string, ProviderTelemetryStats>(_providers.Count, StringComparer.Ordinal);
            foreach (var (key, state) in _providers)
            {
                var (avg, p95) = state.Latencies.ComputeStats();
                providers[key] = new ProviderTelemetryStats(
                    SuccessCount: state.SuccessCount,
                    FailureCount: state.FailureCount,
                    AvgLatencyMs: avg,
                    P95LatencyMs: p95,
                    LastSuccessAtUtc: state.LastSuccessAtUtc,
                    LastFailureAtUtc: state.LastFailureAtUtc,
                    LastFailureCode: state.LastFailureCode);
            }

            var hourly = new HourlyTelemetryBucket[24];
            for (var h = 0; h < 24; h++)
            {
                var b = _hourly[h];
                hourly[h] = new HourlyTelemetryBucket(
                    HourUtc: h,
                    LlmRequests: b.LlmRequests,
                    RecognitionRequests: b.RecognitionRequests,
                    TryOnRequests: b.TryOnRequests,
                    TryOnCacheHits: b.TryOnCacheHits,
                    WeatherRequests: b.WeatherRequests,
                    Fallbacks: b.Fallbacks,
                    Errors: b.Errors,
                    RateLimited: b.RateLimited);
            }

            return new TelemetrySnapshot(
                StartedAtUtc: _startedAtUtc,
                CurrentUtcDate: _activeUtcDate,
                Capabilities: capabilities,
                Providers: providers,
                HourlyUtc: hourly,
                RateLimitRejectedToday: _rateLimitRejectedToday);
        }
    }

    public static int ExtractSafeStatusCode(Exception error) => error switch
    {
        AiProviderException ex => ex.StatusCode,
        OperationCanceledException => 504,
        HttpRequestException or IOException => 502,
        _ => 500
    };

    private void EnsureCurrentUtcDay(DateTimeOffset now)
    {
        var day = FormatDate(now);
        if (string.Equals(_activeUtcDate, day, StringComparison.Ordinal))
            return;

        for (var i = 0; i < _hourly.Length; i++)
            _hourly[i].Reset();
        _rateLimitRejectedToday = 0;
        _activeUtcDate = day;
    }

    private static string FormatDate(DateTimeOffset timestamp) =>
        timestamp.UtcDateTime.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture);

    private sealed class CapabilityState
    {
        public long TotalRequests;
        public long SuccessCount;
        public long FailureCount;
        public long FallbackCount;
        public long CacheHitCount;
        public long CacheMissCount;
        public readonly LatencyRingBuffer Latencies = new(128);
    }

    private sealed class ProviderState
    {
        public long SuccessCount;
        public long FailureCount;
        public DateTimeOffset? LastSuccessAtUtc;
        public DateTimeOffset? LastFailureAtUtc;
        public int? LastFailureCode;
        public readonly LatencyRingBuffer Latencies = new(64);
    }

    private sealed class HourlyState
    {
        public int LlmRequests;
        public int RecognitionRequests;
        public int TryOnRequests;
        public int TryOnCacheHits;
        public int WeatherRequests;
        public int Fallbacks;
        public int Errors;
        public int RateLimited;

        public void Reset()
        {
            LlmRequests = 0;
            RecognitionRequests = 0;
            TryOnRequests = 0;
            TryOnCacheHits = 0;
            WeatherRequests = 0;
            Fallbacks = 0;
            Errors = 0;
            RateLimited = 0;
        }
    }

    private sealed class LatencyRingBuffer(int capacity)
    {
        private readonly double[] _samples = new double[capacity];
        private int _index;
        private int _count;

        public void Add(double value)
        {
            _samples[_index] = value;
            _index = (_index + 1) % _samples.Length;
            if (_count < _samples.Length) _count++;
        }

        public (double Avg, double P95) ComputeStats()
        {
            if (_count == 0) return (0d, 0d);

            var copy = new double[_count];
            Array.Copy(_samples, copy, _count);
            Array.Sort(copy);

            double sum = 0;
            for (var i = 0; i < _count; i++)
                sum += copy[i];

            var p95Index = (int)Math.Ceiling(_count * 0.95) - 1;
            p95Index = Math.Clamp(p95Index, 0, _count - 1);

            return (
                Math.Round(sum / _count, 1),
                Math.Round(copy[p95Index], 1));
        }
    }
}
