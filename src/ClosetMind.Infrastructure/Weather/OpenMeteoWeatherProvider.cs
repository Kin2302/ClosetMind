using System.Diagnostics;
using System.Globalization;
using System.Text.Json;
using ClosetMind.Application.Abstractions;
using ClosetMind.Application.Models;
using ClosetMind.Application.Options;
using ClosetMind.Application.Services;
using Microsoft.Extensions.Caching.Memory;
using Microsoft.Extensions.Options;

namespace ClosetMind.Infrastructure.Weather;

public sealed class OpenMeteoWeatherProvider(
    IHttpClientFactory clients,
    IMemoryCache cache,
    IOptions<WeatherOptions> options,
    TimeProvider time,
    SystemTelemetryTracker telemetry) : IWeatherProvider
{
    private const int MaxResponseBytes = 64 * 1024;
    private static readonly IReadOnlyDictionary<DateOnly, DailyWeatherSummary> Empty =
        new Dictionary<DateOnly, DailyWeatherSummary>();

    public async Task<WeatherLookupResult> GetDailyForecastAsync(WeeklyLocation? location, CancellationToken ct)
    {
        if (location is null)
            return new(Empty, Unavailable: false);

        ct.ThrowIfCancellationRequested();

        // Làm tròn 0.01° (~1.1 km) theo ngày UTC để tăng tỷ lệ hit cache.
        var lat = Math.Round(location.Latitude, 2, MidpointRounding.AwayFromZero);
        var lon = Math.Round(location.Longitude, 2, MidpointRounding.AwayFromZero);
        var latText = lat.ToString("0.00", CultureInfo.InvariantCulture);
        var lonText = lon.ToString("0.00", CultureInfo.InvariantCulture);
        var dayBucket = time.GetUtcNow().UtcDateTime.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture);
        var cacheKey = $"openmeteo:daily:{latText}:{lonText}:{dayBucket}";

        if (cache.TryGetValue<IReadOnlyDictionary<DateOnly, DailyWeatherSummary>>(cacheKey, out var cached) && cached is not null)
        {
            telemetry.RecordCapabilityOutcome("weather", true, 0, cacheHit: true);
            return new(cached, Unavailable: false);
        }

        var url = $"https://api.open-meteo.com/v1/forecast?latitude={latText}&longitude={lonText}" +
                  "&daily=weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max&timezone=auto&forecast_days=14";

        using var deadline = CancellationTokenSource.CreateLinkedTokenSource(ct);
        deadline.CancelAfter(TimeSpan.FromSeconds(options.Value.TimeoutSeconds));
        var token = deadline.Token;
        var start = Stopwatch.GetTimestamp();

        try
        {
            using var client = clients.CreateClient("OpenMeteo");
            using var response = await client.GetAsync(url, HttpCompletionOption.ResponseHeadersRead, token);
            if (!response.IsSuccessStatusCode)
            {
                var elapsedMs = Stopwatch.GetElapsedTime(start).TotalMilliseconds;
                telemetry.RecordProviderAttempt("weather:open-meteo", false, elapsedMs, (int)response.StatusCode);
                telemetry.RecordCapabilityOutcome("weather", false, elapsedMs, cacheHit: false);
                return new(Empty, Unavailable: true);
            }

            await using var stream = await response.Content.ReadAsStreamAsync(token);
            var bytes = await ReadLimitedAsync(stream, MaxResponseBytes, token);
            if (bytes is null)
            {
                var elapsedMs = Stopwatch.GetElapsedTime(start).TotalMilliseconds;
                telemetry.RecordProviderAttempt("weather:open-meteo", false, elapsedMs, 502);
                telemetry.RecordCapabilityOutcome("weather", false, elapsedMs, cacheHit: false);
                return new(Empty, Unavailable: true);
            }

            var parsed = ParseForecast(bytes);
            if (parsed.Count == 0)
            {
                var elapsedMs = Stopwatch.GetElapsedTime(start).TotalMilliseconds;
                telemetry.RecordProviderAttempt("weather:open-meteo", false, elapsedMs, 502);
                telemetry.RecordCapabilityOutcome("weather", false, elapsedMs, cacheHit: false);
                return new(Empty, Unavailable: true);
            }

            var successMs = Stopwatch.GetElapsedTime(start).TotalMilliseconds;
            telemetry.RecordProviderAttempt("weather:open-meteo", true, successMs);
            telemetry.RecordCapabilityOutcome("weather", true, successMs, cacheHit: false);

            cache.Set<IReadOnlyDictionary<DateOnly, DailyWeatherSummary>>(cacheKey, parsed, new MemoryCacheEntryOptions
            {
                AbsoluteExpirationRelativeToNow = TimeSpan.FromMinutes(options.Value.CacheTtlMinutes),
                Size = 4096
            });
            return new(parsed, Unavailable: false);
        }
        catch (OperationCanceledException) when (ct.IsCancellationRequested)
        {
            throw;
        }
        catch (Exception error) when (error is HttpRequestException or IOException or OperationCanceledException or JsonException or FormatException or KeyNotFoundException or InvalidOperationException)
        {
            var elapsedMs = Stopwatch.GetElapsedTime(start).TotalMilliseconds;
            telemetry.RecordProviderAttempt("weather:open-meteo", false, elapsedMs, SystemTelemetryTracker.ExtractSafeStatusCode(error));
            telemetry.RecordCapabilityOutcome("weather", false, elapsedMs, cacheHit: false);
            return new(Empty, Unavailable: true);
        }
    }

    private static async Task<byte[]?> ReadLimitedAsync(Stream stream, int limit, CancellationToken ct)
    {
        using var output = new MemoryStream();
        var buffer = new byte[4096];
        int count;
        while ((count = await stream.ReadAsync(buffer, ct)) > 0)
        {
            if (output.Length + count > limit) return null;
            await output.WriteAsync(buffer.AsMemory(0, count), ct);
        }
        return output.ToArray();
    }

    private static Dictionary<DateOnly, DailyWeatherSummary> ParseForecast(byte[] bytes)
    {
        using var document = JsonDocument.Parse(bytes);
        var daily = document.RootElement.GetProperty("daily");
        var dates = daily.GetProperty("time");
        var codes = daily.GetProperty("weather_code");
        var mins = daily.GetProperty("temperature_2m_min");
        var maxs = daily.GetProperty("temperature_2m_max");
        var hasRain = daily.TryGetProperty("precipitation_probability_max", out var rain) &&
                      rain.ValueKind == JsonValueKind.Array;

        if (dates.ValueKind != JsonValueKind.Array || codes.ValueKind != JsonValueKind.Array ||
            mins.ValueKind != JsonValueKind.Array || maxs.ValueKind != JsonValueKind.Array)
            throw new FormatException();

        var count = Math.Min(Math.Min(dates.GetArrayLength(), codes.GetArrayLength()),
            Math.Min(mins.GetArrayLength(), maxs.GetArrayLength()));
        var result = new Dictionary<DateOnly, DailyWeatherSummary>(count);

        for (var i = 0; i < count; i++)
        {
            var dateStr = dates[i].GetString();
            if (!DateOnly.TryParseExact(dateStr, "yyyy-MM-dd", CultureInfo.InvariantCulture, DateTimeStyles.None, out var date))
                continue;
            if (codes[i].ValueKind != JsonValueKind.Number ||
                mins[i].ValueKind != JsonValueKind.Number ||
                maxs[i].ValueKind != JsonValueKind.Number)
                continue;

            var code = codes[i].GetInt32();
            var minC = Math.Round(mins[i].GetDouble(), 1);
            var maxC = Math.Round(maxs[i].GetDouble(), 1);
            int? rainProb = hasRain && i < rain.GetArrayLength() && rain[i].ValueKind == JsonValueKind.Number
                ? Math.Clamp(rain[i].GetInt32(), 0, 100)
                : null;
            var (conditionCode, conditionVi) = MapWmoCode(code);
            result[date] = new(date, minC, maxC, rainProb, conditionCode, conditionVi);
        }
        return result;
    }

    private static (string Code, string LabelVi) MapWmoCode(int code) => code switch
    {
        0 => ("clear", "Trời quang"),
        1 or 2 => ("partly_cloudy", "Ít mây"),
        3 => ("cloudy", "Nhiều mây"),
        45 or 48 => ("fog", "Sương mù"),
        51 or 53 or 55 or 56 or 57 => ("drizzle", "Mưa phùn"),
        61 or 63 or 65 or 66 or 67 or 80 or 81 or 82 => ("rain", "Có mưa"),
        71 or 73 or 75 or 77 or 85 or 86 => ("snow", "Có tuyết"),
        95 or 96 or 99 => ("storm", "Mưa dông"),
        _ => ("unknown", "Thời tiết thay đổi")
    };
}
