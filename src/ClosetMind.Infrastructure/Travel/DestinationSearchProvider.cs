using System.Diagnostics;
using System.Globalization;
using System.Net.Http.Json;
using System.Text;
using System.Text.Json;
using ClosetMind.Application.Abstractions;
using ClosetMind.Application.Models;
using ClosetMind.Application.Options;
using ClosetMind.Application.Services;
using Microsoft.Extensions.Caching.Memory;
using Microsoft.Extensions.Options;

namespace ClosetMind.Infrastructure.Travel;

public sealed class DestinationSearchProvider(
    IHttpClientFactory clients,
    IMemoryCache cache,
    IOptions<GeminiOptions> geminiOptions,
    IOptions<WeatherOptions> weatherOptions,
    SystemTelemetryTracker telemetry) : IDestinationSearchProvider
{
    private const int MaxGeoResponseBytes = 32 * 1024;
    private const int MaxGeminiResponseBytes = 128 * 1024;
    private static readonly TimeSpan CacheTtl = TimeSpan.FromHours(12);

    private static readonly (string Key, string DisplayName, string Country, double Lat, double Lon)[] VietnamDestinations =
    [
        ("da lat", "Đà Lạt", "Việt Nam", 11.9404, 108.4583),
        ("dalat", "Đà Lạt", "Việt Nam", 11.9404, 108.4583),
        ("hoi an", "Hội An", "Việt Nam", 15.8801, 108.3380),
        ("phu quoc", "Phú Quốc", "Việt Nam", 10.2899, 103.9840),
        ("sa pa", "Sa Pa", "Việt Nam", 22.3364, 103.8438),
        ("sapa", "Sa Pa", "Việt Nam", 22.3364, 103.8438),
        ("da nang", "Đà Nẵng", "Việt Nam", 16.0544, 108.2022),
        ("nha trang", "Nha Trang", "Việt Nam", 12.2388, 109.1967),
        ("hue", "Huế", "Việt Nam", 16.4637, 107.5909),
        ("ha noi", "Hà Nội", "Việt Nam", 21.0285, 105.8542),
        ("tp.hcm", "TP. Hồ Chí Minh", "Việt Nam", 10.8231, 106.6297),
        ("ho chi minh", "TP. Hồ Chí Minh", "Việt Nam", 10.8231, 106.6297),
        ("sai gon", "TP. Hồ Chí Minh", "Việt Nam", 10.8231, 106.6297),
        ("ninh binh", "Ninh Bình", "Việt Nam", 20.2506, 105.9745),
        ("ha long", "Hạ Long", "Việt Nam", 20.9101, 107.1839),
        ("mang den", "Măng Đen", "Việt Nam", 14.6020, 108.2886),
        ("can tho", "Cần Thơ", "Việt Nam", 10.0452, 105.7469),
        ("vung tau", "Vũng Tàu", "Việt Nam", 10.3460, 107.0843),
        ("quy nhon", "Quy Nhơn", "Việt Nam", 13.7820, 109.2197),
        ("hai phong", "Hải Phòng", "Việt Nam", 20.8449, 106.6881)
    ];

    public async Task<DestinationSearchOutcome> SearchAsync(
        string destination,
        WeeklyLocation? providedLocation,
        string[] concepts,
        string? userNeeds,
        CancellationToken ct)
    {
        ct.ThrowIfCancellationRequested();
        var cleanQuery = destination.Trim();
        var cleanConcepts = concepts
            .Where(c => !string.IsNullOrWhiteSpace(c))
            .Select(c => c.Trim())
            .Distinct(StringComparer.OrdinalIgnoreCase)
            .Take(5)
            .ToArray();

        var normDest = NormalizeKey(cleanQuery);
        var normConcepts = string.Join(",", cleanConcepts.Select(NormalizeKey).OrderBy(x => x, StringComparer.Ordinal));
        var coordBucket = providedLocation is null
            ? "auto"
            : $"{Math.Round(providedLocation.Latitude, 2):0.00}:{Math.Round(providedLocation.Longitude, 2):0.00}";
        var cacheKey = $"dest:v1:{normDest}:{normConcepts}:{coordBucket}";

        if (cache.TryGetValue<DestinationInsight>(cacheKey, out var cached) && cached is not null)
        {
            return new DestinationSearchOutcome(cached, CacheHit: true, UsedFallback: !cached.UsedLiveSearch, LatencyMs: 0);
        }

        var totalStart = Stopwatch.GetTimestamp();

        // Step A: Resolve coordinates via Open-Meteo Geocoding or built-in VN dictionary
        var (resolvedName, country, coordinates) = await ResolveCoordinatesAsync(cleanQuery, providedLocation, ct);

        // Step B: Search destination context + dress etiquette via Gemini Google Search Grounding
        var searchResult = await TryGeminiGroundingAsync(resolvedName, country, cleanConcepts, userNeeds, ct);

        var insight = new DestinationInsight(
            Query: cleanQuery,
            ResolvedName: resolvedName,
            Country: country,
            Coordinates: coordinates,
            VibeSummary: searchResult.VibeSummary,
            DressEtiquette: searchResult.DressEtiquette,
            SuggestedConcepts: searchResult.SuggestedConcepts.Length > 0
                ? searchResult.SuggestedConcepts
                : DefaultSuggestedConcepts(cleanConcepts),
            UsedLiveSearch: searchResult.UsedLiveSearch,
            Sources: searchResult.Sources);

        cache.Set(cacheKey, insight, new MemoryCacheEntryOptions
        {
            AbsoluteExpirationRelativeToNow = CacheTtl,
            Size = 8192
        });

        var latencyMs = Math.Max(0, (int)Math.Round(Stopwatch.GetElapsedTime(totalStart).TotalMilliseconds));
        return new DestinationSearchOutcome(
            Insight: insight,
            CacheHit: false,
            UsedFallback: !searchResult.UsedLiveSearch,
            LatencyMs: latencyMs);
    }

    private async Task<(string ResolvedName, string? Country, WeeklyLocation? Coordinates)> ResolveCoordinatesAsync(
        string query,
        WeeklyLocation? providedLocation,
        CancellationToken ct)
    {
        var normalized = NormalizeKey(query);
        var localMatch = VietnamDestinations.FirstOrDefault(item =>
            string.Equals(item.Key, normalized, StringComparison.Ordinal) ||
            normalized.Contains(item.Key, StringComparison.Ordinal));

        if (providedLocation is not null)
        {
            var displayName = localMatch.Key is not null ? localMatch.DisplayName : query;
            var country = localMatch.Key is not null ? localMatch.Country : null;
            return (displayName, country, providedLocation);
        }

        var geoTimeout = Math.Clamp(weatherOptions.Value.TimeoutSeconds, 2, 5);
        using var attemptCts = CancellationTokenSource.CreateLinkedTokenSource(ct);
        attemptCts.CancelAfter(TimeSpan.FromSeconds(geoTimeout));

        var start = Stopwatch.GetTimestamp();
        try
        {
            var url = $"https://geocoding-api.open-meteo.com/v1/search?name={Uri.EscapeDataString(query)}&count=3&language=vi&format=json";
            using var client = clients.CreateClient("OpenMeteo");
            using var response = await client.GetAsync(url, HttpCompletionOption.ResponseHeadersRead, attemptCts.Token);
            var elapsedMs = Stopwatch.GetElapsedTime(start).TotalMilliseconds;

            if (!response.IsSuccessStatusCode)
            {
                telemetry.RecordProviderAttempt("search:open-meteo-geo", success: false, elapsedMs, (int)response.StatusCode);
            }
            else
            {
                await using var stream = await response.Content.ReadAsStreamAsync(attemptCts.Token);
                var bytes = await TryOnImageHelper.ReadBoundedAsync(stream, MaxGeoResponseBytes, 502, attemptCts.Token);
                using var doc = JsonDocument.Parse(bytes);
                if (doc.RootElement.TryGetProperty("results", out var results) &&
                    results.ValueKind == JsonValueKind.Array &&
                    results.GetArrayLength() > 0)
                {
                    var first = results[0];
                    if (first.TryGetProperty("latitude", out var latEl) &&
                        first.TryGetProperty("longitude", out var lonEl) &&
                        latEl.TryGetDouble(out var lat) &&
                        lonEl.TryGetDouble(out var lon))
                    {
                        var name = first.TryGetProperty("name", out var nEl) && nEl.ValueKind == JsonValueKind.String
                            ? nEl.GetString()?.Trim()
                            : null;
                        var country = first.TryGetProperty("country", out var cEl) && cEl.ValueKind == JsonValueKind.String
                            ? cEl.GetString()?.Trim()
                            : null;

                        telemetry.RecordProviderAttempt("search:open-meteo-geo", success: true, elapsedMs);
                        return (
                            string.IsNullOrWhiteSpace(name) ? query : name,
                            string.IsNullOrWhiteSpace(country) ? null : country,
                            new WeeklyLocation { Latitude = lat, Longitude = lon });
                    }
                }
                telemetry.RecordProviderAttempt("search:open-meteo-geo", success: true, elapsedMs);
            }
        }
        catch (OperationCanceledException) when (ct.IsCancellationRequested)
        {
            throw;
        }
        catch
        {
            var elapsedMs = Stopwatch.GetElapsedTime(start).TotalMilliseconds;
            telemetry.RecordProviderAttempt("search:open-meteo-geo", success: false, elapsedMs, 504);
        }

        if (localMatch.Key is not null)
        {
            return (localMatch.DisplayName, localMatch.Country, new WeeklyLocation
            {
                Latitude = localMatch.Lat,
                Longitude = localMatch.Lon
            });
        }

        return (query, null, null);
    }

    private sealed record GroundingSearchResult(
        string VibeSummary,
        string? DressEtiquette,
        string[] SuggestedConcepts,
        bool UsedLiveSearch,
        DestinationSource[] Sources);

    private async Task<GroundingSearchResult> TryGeminiGroundingAsync(
        string resolvedName,
        string? country,
        string[] concepts,
        string? userNeeds,
        CancellationToken ct)
    {
        var settings = geminiOptions.Value;
        if (string.IsNullOrWhiteSpace(settings.ApiKey))
            return BuildFallbackInsight(resolvedName, concepts);

        var locationLabel = string.IsNullOrWhiteSpace(country) ? resolvedName : $"{resolvedName}, {country}";
        var conceptLabel = concepts.Length > 0 ? string.Join(", ", concepts) : "tối giản, dễ phối";
        var needsLabel = string.IsNullOrWhiteSpace(userNeeds) ? "không có yêu cầu đặc biệt" : userNeeds.Trim();

        var prompt = $$"""
            Hãy tìm thông tin ngắn gọn về đặc trưng du lịch, không khí và gợi ý ăn mặc phù hợp tại địa điểm "{{locationLabel}}" cho chuyến đi theo concept "{{conceptLabel}}" (nhu cầu thêm: "{{needsLabel}}").
            Chỉ trả về duy nhất một JSON object hợp lệ (không thêm markdown hay giải thích ngoài JSON) theo mẫu:
            {
              "vibeSummary": "1-2 câu tiếng Việt mô tả không khí/bối cảnh ăn mặc nổi bật tại địa điểm.",
              "dressEtiquette": "1 câu ngắn tiếng Việt về lưu ý trang phục hoặc giữ ấm/chống nắng/kín đáo nếu có (hoặc null).",
              "suggestedConcepts": ["tối đa 3 tag ngắn tiếng Việt"]
            }
            """;

        var endpoint = $"https://generativelanguage.googleapis.com/v1beta/models/{Uri.EscapeDataString(settings.Model)}:generateContent";
        var payload = new
        {
            contents = new[]
            {
                new
                {
                    role = "user",
                    parts = new[] { new { text = prompt } }
                }
            },
            tools = new[]
            {
                new { google_search = new { } }
            },
            generationConfig = new
            {
                maxOutputTokens = 512,
                temperature = 0.3
            }
        };

        var attemptBudget = Math.Clamp(settings.TimeoutSeconds, 4, 12);
        using var attemptCts = CancellationTokenSource.CreateLinkedTokenSource(ct);
        attemptCts.CancelAfter(TimeSpan.FromSeconds(attemptBudget));
        var start = Stopwatch.GetTimestamp();

        try
        {
            using var message = new HttpRequestMessage(HttpMethod.Post, endpoint)
            {
                Content = JsonContent.Create(payload)
            };
            message.Headers.Add("x-goog-api-key", settings.ApiKey);

            using var client = clients.CreateClient("Gemini");
            using var response = await client.SendAsync(message, HttpCompletionOption.ResponseHeadersRead, attemptCts.Token);
            var elapsedMs = Stopwatch.GetElapsedTime(start).TotalMilliseconds;

            if (!response.IsSuccessStatusCode)
            {
                telemetry.RecordProviderAttempt("search:gemini-grounding", success: false, elapsedMs, (int)response.StatusCode);
                return BuildFallbackInsight(resolvedName, concepts);
            }

            await using var stream = await response.Content.ReadAsStreamAsync(attemptCts.Token);
            var bytes = await TryOnImageHelper.ReadBoundedAsync(stream, MaxGeminiResponseBytes, 502, attemptCts.Token);
            using var document = JsonDocument.Parse(bytes);
            var root = document.RootElement;

            if (!root.TryGetProperty("candidates", out var candidates) ||
                candidates.ValueKind != JsonValueKind.Array ||
                candidates.GetArrayLength() == 0)
            {
                telemetry.RecordProviderAttempt("search:gemini-grounding", success: false, elapsedMs, 502);
                return BuildFallbackInsight(resolvedName, concepts);
            }

            var candidate = candidates[0];
            var rawText = ExtractCandidateText(candidate);
            var parsed = ParseLenientJson(rawText, resolvedName, concepts);
            var sources = ExtractVerifiedSources(candidate);

            telemetry.RecordProviderAttempt("search:gemini-grounding", success: true, elapsedMs);
            return parsed with
            {
                UsedLiveSearch = true,
                Sources = sources
            };
        }
        catch (OperationCanceledException) when (ct.IsCancellationRequested)
        {
            throw;
        }
        catch
        {
            var elapsedMs = Stopwatch.GetElapsedTime(start).TotalMilliseconds;
            telemetry.RecordProviderAttempt("search:gemini-grounding", success: false, elapsedMs, 502);
            return BuildFallbackInsight(resolvedName, concepts);
        }
    }

    private static string ExtractCandidateText(JsonElement candidate)
    {
        if (!candidate.TryGetProperty("content", out var content) ||
            !content.TryGetProperty("parts", out var parts) ||
            parts.ValueKind != JsonValueKind.Array)
            return "";

        var sb = new StringBuilder();
        foreach (var part in parts.EnumerateArray())
        {
            if (part.TryGetProperty("thought", out var thought) && thought.ValueKind == JsonValueKind.True)
                continue;
            if (part.TryGetProperty("text", out var text) && text.ValueKind == JsonValueKind.String)
                sb.Append(text.GetString());
        }
        return sb.ToString();
    }

    private static GroundingSearchResult ParseLenientJson(string rawText, string resolvedName, string[] concepts)
    {
        var fallback = BuildFallbackInsight(resolvedName, concepts);
        if (string.IsNullOrWhiteSpace(rawText))
            return fallback;

        var cleaned = rawText.Trim();
        if (cleaned.StartsWith("```", StringComparison.Ordinal))
        {
            var firstNewline = cleaned.IndexOf('\n');
            if (firstNewline >= 0) cleaned = cleaned[(firstNewline + 1)..];
            var lastFence = cleaned.LastIndexOf("```", StringComparison.Ordinal);
            if (lastFence >= 0) cleaned = cleaned[..lastFence];
            cleaned = cleaned.Trim();
        }

        var firstBrace = cleaned.IndexOf('{');
        var lastBrace = cleaned.LastIndexOf('}');
        if (firstBrace >= 0 && lastBrace > firstBrace)
            cleaned = cleaned[firstBrace..(lastBrace + 1)];

        try
        {
            using var doc = JsonDocument.Parse(cleaned);
            var root = doc.RootElement;
            if (root.ValueKind != JsonValueKind.Object)
                return fallback;

            var vibe = root.TryGetProperty("vibeSummary", out var vibeEl) && vibeEl.ValueKind == JsonValueKind.String
                ? vibeEl.GetString()?.Trim()
                : null;
            var etiquette = root.TryGetProperty("dressEtiquette", out var etEl) && etEl.ValueKind == JsonValueKind.String
                ? etEl.GetString()?.Trim()
                : null;

            var suggested = new List<string>();
            if (root.TryGetProperty("suggestedConcepts", out var scEl) && scEl.ValueKind == JsonValueKind.Array)
            {
                foreach (var entry in scEl.EnumerateArray())
                {
                    if (entry.ValueKind != JsonValueKind.String) continue;
                    var val = entry.GetString()?.Trim();
                    if (!string.IsNullOrWhiteSpace(val) && val.Length <= 40 && !suggested.Contains(val, StringComparer.OrdinalIgnoreCase))
                    {
                        suggested.Add(val);
                        if (suggested.Count == 3) break;
                    }
                }
            }

            return new GroundingSearchResult(
                VibeSummary: string.IsNullOrWhiteSpace(vibe) ? fallback.VibeSummary : Truncate(vibe, 320),
                DressEtiquette: string.IsNullOrWhiteSpace(etiquette) ? null : Truncate(etiquette, 220),
                SuggestedConcepts: suggested.Count > 0 ? [.. suggested] : fallback.SuggestedConcepts,
                UsedLiveSearch: true,
                Sources: []);
        }
        catch (JsonException)
        {
            return fallback;
        }
    }

    private static DestinationSource[] ExtractVerifiedSources(JsonElement candidate)
    {
        if (!candidate.TryGetProperty("groundingMetadata", out var gm) ||
            !gm.TryGetProperty("groundingChunks", out var chunks) ||
            chunks.ValueKind != JsonValueKind.Array)
            return [];

        var list = new List<DestinationSource>();
        var seenUrls = new HashSet<string>(StringComparer.OrdinalIgnoreCase);

        foreach (var chunk in chunks.EnumerateArray())
        {
            if (!chunk.TryGetProperty("web", out var web) || web.ValueKind != JsonValueKind.Object)
                continue;

            var rawUri = web.TryGetProperty("uri", out var uriEl) && uriEl.ValueKind == JsonValueKind.String
                ? uriEl.GetString()?.Trim()
                : null;
            if (string.IsNullOrWhiteSpace(rawUri) || rawUri.Length > 500)
                continue;

            if (!Uri.TryCreate(rawUri, UriKind.Absolute, out var parsedUri) ||
                !string.Equals(parsedUri.Scheme, "https", StringComparison.OrdinalIgnoreCase) ||
                !string.IsNullOrEmpty(parsedUri.UserInfo))
                continue;

            var cleanUrl = parsedUri.ToString();
            if (!seenUrls.Add(cleanUrl))
                continue;

            var title = web.TryGetProperty("title", out var titleEl) && titleEl.ValueKind == JsonValueKind.String
                ? titleEl.GetString()?.Trim()
                : null;
            var safeTitle = string.IsNullOrWhiteSpace(title) ? parsedUri.Host : Truncate(title, 80);

            list.Add(new DestinationSource(safeTitle, cleanUrl));
            if (list.Count == 3) break;
        }

        return [.. list];
    }

    private static GroundingSearchResult BuildFallbackInsight(string resolvedName, string[] concepts)
    {
        var conceptText = concepts.Length > 0 ? string.Join(", ", concepts) : "gọn nhẹ, dễ phối nhiều ngày";
        return new GroundingSearchResult(
            VibeSummary: $"Chuyến đi {resolvedName} ưu tiên trang phục theo hướng {conceptText}, dễ xoay vòng giữa các hoạt động trong ngày.",
            DressEtiquette: "Ưu tiên món đồ dễ phối lớp và chuẩn bị thêm lựa chọn kín đáo nếu có lịch trình tham quan văn hóa.",
            SuggestedConcepts: DefaultSuggestedConcepts(concepts),
            UsedLiveSearch: false,
            Sources: []);
    }

    private static string[] DefaultSuggestedConcepts(string[] concepts) =>
        concepts.Length > 0 ? [.. concepts.Take(3)] : ["Tối giản gọn nhẹ", "Dễ phối lớp"];

    private static string Truncate(string value, int maxLen) =>
        value.Length <= maxLen ? value : value[..maxLen].TrimEnd() + "…";

    private static string NormalizeKey(string input)
    {
        var normalized = input.Trim().ToLowerInvariant().Normalize(NormalizationForm.FormD);
        var sb = new StringBuilder(normalized.Length);
        foreach (var ch in normalized)
        {
            if (CharUnicodeInfo.GetUnicodeCategory(ch) == UnicodeCategory.NonSpacingMark)
                continue;
            sb.Append(ch == 'đ' ? 'd' : ch);
        }
        return string.Join(' ', sb.ToString().Split(' ', StringSplitOptions.RemoveEmptyEntries));
    }
}
