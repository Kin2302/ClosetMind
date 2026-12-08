using System.Diagnostics;
using System.Globalization;
using System.Text.Json;
using ClosetMind.Application.Abstractions;
using ClosetMind.Application.Models;
using ClosetMind.Application.Options;
using ClosetMind.Application.Services;
using Microsoft.Extensions.Caching.Memory;
using Microsoft.Extensions.Logging;
using Microsoft.Extensions.Options;

namespace ClosetMind.Infrastructure.Weather;

public sealed class OpenMeteoWeatherProvider(
    IHttpClientFactory clients,
    IMemoryCache cache,
    IOptions<WeatherOptions> options,
    TimeProvider time,
    SystemTelemetryTracker telemetry,
    ILogger<OpenMeteoWeatherProvider>? logger = null) : IWeatherProvider
{
    private const int MaxResponseBytes = 64 * 1024;
    private const int MaxMetNoResponseBytes = 256 * 1024;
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

        var openMeteoUrl =
            $"https://api.open-meteo.com/v1/forecast?latitude={latText}&longitude={lonText}" +
            "&daily=weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max,apparent_temperature_max,apparent_temperature_min,wind_speed_10m_max,uv_index_max&timezone=auto&forecast_days=14";

        var totalTimeoutSeconds = Math.Max(1, options.Value.TimeoutSeconds);
        using var deadline = CancellationTokenSource.CreateLinkedTokenSource(ct);
        deadline.CancelAfter(TimeSpan.FromSeconds(totalTimeoutSeconds));
        var totalStart = Stopwatch.GetTimestamp();

        var primaryBudget = totalTimeoutSeconds <= 2
            ? TimeSpan.FromSeconds(totalTimeoutSeconds)
            : TimeSpan.FromSeconds(Math.Min(6, totalTimeoutSeconds - 2));

        using (var primaryDeadline = CancellationTokenSource.CreateLinkedTokenSource(deadline.Token))
        {
            primaryDeadline.CancelAfter(primaryBudget);
            var primary = await TryFetchAsync(
                clientName: "OpenMeteo",
                providerKey: "weather:open-meteo",
                url: openMeteoUrl,
                maxBytes: MaxResponseBytes,
                parser: ParseForecast,
                callerCt: ct,
                attemptCt: primaryDeadline.Token);

            if (primary is not null)
            {
                var elapsedMs = Stopwatch.GetElapsedTime(totalStart).TotalMilliseconds;
                telemetry.RecordCapabilityOutcome("weather", true, elapsedMs, cacheHit: false, usedFallback: false);
                CacheForecast(cacheKey, primary);
                return new(primary, Unavailable: false);
            }
        }

        if (deadline.IsCancellationRequested)
        {
            var elapsedMs = Stopwatch.GetElapsedTime(totalStart).TotalMilliseconds;
            telemetry.RecordCapabilityOutcome("weather", false, elapsedMs, cacheHit: false, usedFallback: false);
            return new(Empty, Unavailable: true);
        }

        var metNoUrl = $"https://api.met.no/weatherapi/locationforecast/2.0/compact?lat={latText}&lon={lonText}";
        var fallback = await TryFetchAsync(
            clientName: "MetNo",
            providerKey: "weather:met-no",
            url: metNoUrl,
            maxBytes: MaxMetNoResponseBytes,
            parser: bytes => ParseMetNoForecast(bytes, lon),
            callerCt: ct,
            attemptCt: deadline.Token);

        var totalElapsedMs = Stopwatch.GetElapsedTime(totalStart).TotalMilliseconds;
        if (fallback is not null)
        {
            telemetry.RecordCapabilityOutcome("weather", true, totalElapsedMs, cacheHit: false, usedFallback: true);
            CacheForecast(cacheKey, fallback);
            return new(fallback, Unavailable: false);
        }

        telemetry.RecordCapabilityOutcome("weather", false, totalElapsedMs, cacheHit: false, usedFallback: true);
        return new(Empty, Unavailable: true);
    }

    private void CacheForecast(string cacheKey, IReadOnlyDictionary<DateOnly, DailyWeatherSummary> parsed)
    {
        cache.Set(cacheKey, parsed, new MemoryCacheEntryOptions
        {
            AbsoluteExpirationRelativeToNow = TimeSpan.FromMinutes(options.Value.CacheTtlMinutes),
            Size = 4096
        });
    }

    private async Task<Dictionary<DateOnly, DailyWeatherSummary>?> TryFetchAsync(
        string clientName,
        string providerKey,
        string url,
        int maxBytes,
        Func<byte[], Dictionary<DateOnly, DailyWeatherSummary>> parser,
        CancellationToken callerCt,
        CancellationToken attemptCt)
    {
        var start = Stopwatch.GetTimestamp();
        try
        {
            using var client = clients.CreateClient(clientName);
            using var response = await client.GetAsync(url, HttpCompletionOption.ResponseHeadersRead, attemptCt);
            if (!response.IsSuccessStatusCode)
            {
                var statusCode = (int)response.StatusCode;
                var elapsedMs = Stopwatch.GetElapsedTime(start).TotalMilliseconds;
                telemetry.RecordProviderAttempt(providerKey, false, elapsedMs, statusCode);
                logger?.LogWarning("Weather provider {Provider} returned HTTP {StatusCode}.", providerKey, statusCode);
                return null;
            }

            await using var stream = await response.Content.ReadAsStreamAsync(attemptCt);
            var bytes = await ReadLimitedAsync(stream, maxBytes, attemptCt);
            if (bytes is null)
            {
                var elapsedMs = Stopwatch.GetElapsedTime(start).TotalMilliseconds;
                telemetry.RecordProviderAttempt(providerKey, false, elapsedMs, 502);
                logger?.LogWarning("Weather provider {Provider} exceeded response size limit.", providerKey);
                return null;
            }

            var parsed = parser(bytes);
            if (parsed.Count == 0)
            {
                var elapsedMs = Stopwatch.GetElapsedTime(start).TotalMilliseconds;
                telemetry.RecordProviderAttempt(providerKey, false, elapsedMs, 502);
                logger?.LogWarning("Weather provider {Provider} returned empty forecast.", providerKey);
                return null;
            }

            var successMs = Stopwatch.GetElapsedTime(start).TotalMilliseconds;
            telemetry.RecordProviderAttempt(providerKey, true, successMs);
            return parsed;
        }
        catch (OperationCanceledException) when (callerCt.IsCancellationRequested)
        {
            throw;
        }
        catch (Exception error) when (error is HttpRequestException or IOException or OperationCanceledException or JsonException or FormatException or KeyNotFoundException or InvalidOperationException)
        {
            var statusCode = SystemTelemetryTracker.ExtractSafeStatusCode(error);
            var elapsedMs = Stopwatch.GetElapsedTime(start).TotalMilliseconds;
            telemetry.RecordProviderAttempt(providerKey, false, elapsedMs, statusCode);
            logger?.LogWarning("Weather provider {Provider} failed with status {StatusCode}.", providerKey, statusCode);
            return null;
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
        var hasApparentMin = daily.TryGetProperty("apparent_temperature_min", out var appMin) &&
                             appMin.ValueKind == JsonValueKind.Array;
        var hasApparentMax = daily.TryGetProperty("apparent_temperature_max", out var appMax) &&
                             appMax.ValueKind == JsonValueKind.Array;
        var hasWind = daily.TryGetProperty("wind_speed_10m_max", out var wind) &&
                      wind.ValueKind == JsonValueKind.Array;
        var hasUv = daily.TryGetProperty("uv_index_max", out var uv) &&
                    uv.ValueKind == JsonValueKind.Array;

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
            double? apparentMinC = ReadOptionalDouble(appMin, hasApparentMin, i);
            double? apparentMaxC = ReadOptionalDouble(appMax, hasApparentMax, i);
            double? windMaxKmh = ReadOptionalDouble(wind, hasWind, i);
            double? uvMax = ReadOptionalDouble(uv, hasUv, i);
            var (conditionCode, conditionVi) = MapWmoCode(code);
            result[date] = new(date, minC, maxC, rainProb, conditionCode, conditionVi, apparentMinC, apparentMaxC, windMaxKmh, uvMax);
        }
        return result;
    }

    private static double? ReadOptionalDouble(JsonElement arr, bool available, int index) =>
        available && index < arr.GetArrayLength() && arr[index].ValueKind == JsonValueKind.Number
            ? Math.Round(arr[index].GetDouble(), 1)
            : null;

    private static Dictionary<DateOnly, DailyWeatherSummary> ParseMetNoForecast(byte[] bytes, double longitude)
    {
        using var document = JsonDocument.Parse(bytes);
        var timeseries = document.RootElement.GetProperty("properties").GetProperty("timeseries");
        if (timeseries.ValueKind != JsonValueKind.Array)
            throw new FormatException();

        var offsetHours = (int)Math.Round(longitude / 15.0, MidpointRounding.AwayFromZero);
        var offset = TimeSpan.FromHours(offsetHours);
        var byDate = new Dictionary<DateOnly, (double MinC, double MaxC, int Severity, string Code, string LabelVi, double? WindMaxKmh)>();

        foreach (var entry in timeseries.EnumerateArray())
        {
            if (!entry.TryGetProperty("time", out var timeProp) || timeProp.ValueKind != JsonValueKind.String)
                continue;
            if (!DateTimeOffset.TryParse(timeProp.GetString(), CultureInfo.InvariantCulture, DateTimeStyles.AssumeUniversal, out var utcTime))
                continue;
            if (!entry.TryGetProperty("data", out var dataProp) || dataProp.ValueKind != JsonValueKind.Object)
                continue;
            if (!dataProp.TryGetProperty("instant", out var instantProp) ||
                !instantProp.TryGetProperty("details", out var detailsProp) ||
                !detailsProp.TryGetProperty("air_temperature", out var tempProp) ||
                tempProp.ValueKind != JsonValueKind.Number)
                continue;

            var localDate = DateOnly.FromDateTime(utcTime.ToOffset(offset).DateTime);
            var tempC = Math.Round(tempProp.GetDouble(), 1);
            double? windKmh = detailsProp.TryGetProperty("wind_speed", out var windProp) && windProp.ValueKind == JsonValueKind.Number
                ? Math.Round(windProp.GetDouble() * 3.6, 1)
                : null;
            var symbol = ExtractMetNoSymbol(dataProp);
            var (severity, condCode, condVi) = MapMetNoSymbol(symbol);

            if (!byDate.TryGetValue(localDate, out var acc))
            {
                byDate[localDate] = (tempC, tempC, severity, condCode, condVi, windKmh);
            }
            else
            {
                var nextMin = Math.Min(acc.MinC, tempC);
                var nextMax = Math.Max(acc.MaxC, tempC);
                var nextWind = (acc.WindMaxKmh, windKmh) switch
                {
                    (null, null) => (double?)null,
                    (double a, null) => a,
                    (null, double b) => b,
                    (double a, double b) => Math.Max(a, b)
                };
                var useNewSymbol = severity > acc.Severity;
                byDate[localDate] = (
                    nextMin,
                    nextMax,
                    useNewSymbol ? severity : acc.Severity,
                    useNewSymbol ? condCode : acc.Code,
                    useNewSymbol ? condVi : acc.LabelVi,
                    nextWind);
            }
        }

        var result = new Dictionary<DateOnly, DailyWeatherSummary>(byDate.Count);
        foreach (var (date, item) in byDate)
        {
            result[date] = new(date, item.MinC, item.MaxC, PrecipitationProbability: null, item.Code, item.LabelVi, WindSpeedMaxKmh: item.WindMaxKmh);
        }
        return result;
    }

    private static string? ExtractMetNoSymbol(JsonElement dataProp)
    {
        foreach (var window in new[] { "next_12_hours", "next_6_hours", "next_1_hours" })
        {
            if (dataProp.TryGetProperty(window, out var w) &&
                w.TryGetProperty("summary", out var summary) &&
                summary.TryGetProperty("symbol_code", out var sym) &&
                sym.ValueKind == JsonValueKind.String)
            {
                return sym.GetString();
            }
        }
        return null;
    }

    private static (int Severity, string Code, string LabelVi) MapMetNoSymbol(string? rawSymbol)
    {
        if (string.IsNullOrWhiteSpace(rawSymbol))
            return (1, "partly_cloudy", "Ít mây");

        var baseSymbol = rawSymbol.Split('_')[0].ToLowerInvariant();
        if (baseSymbol.Contains("thunder", StringComparison.Ordinal))
            return (7, "storm", "Mưa dông");
        if (baseSymbol.Contains("sleet", StringComparison.Ordinal) || baseSymbol.Contains("snow", StringComparison.Ordinal))
            return (4, "snow", "Có tuyết");
        if (baseSymbol.Contains("lightrain", StringComparison.Ordinal) || baseSymbol.Contains("drizzle", StringComparison.Ordinal))
            return (5, "drizzle", "Mưa phùn");
        if (baseSymbol.Contains("rain", StringComparison.Ordinal))
            return (6, "rain", "Có mưa");
        if (baseSymbol.Contains("fog", StringComparison.Ordinal))
            return (3, "fog", "Sương mù");
        if (baseSymbol == "cloudy")
            return (2, "cloudy", "Nhiều mây");
        if (baseSymbol is "partlycloudy" or "fair")
            return (1, "partly_cloudy", "Ít mây");
        if (baseSymbol == "clearsky")
            return (0, "clear", "Trời quang");

        return (1, "partly_cloudy", "Ít mây");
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
