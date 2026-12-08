using System.Globalization;
using ClosetMind.Application.Models;

namespace ClosetMind.Application.Services;

/// <summary>
/// Builds clean, compact system context (wear history, inventory gaps, deep weather, season, gender, occasions)
/// injected into LLM prompts across Quick Suggest, Weekly Plan, and Travel Pack.
/// </summary>
internal static class WardrobeContextBuilder
{
    public static GenderIntent ResolveGenderIntent(string? noteOrNeeds, string? styleMemoryGenderPreference)
    {
        var fromText = WeeklyOutfitGuardrails.DetectGenderIntent(noteOrNeeds);
        if (fromText != GenderIntent.Any)
            return fromText;

        return styleMemoryGenderPreference switch
        {
            "men" => GenderIntent.Men,
            "women" => GenderIntent.Women,
            _ => GenderIntent.Any
        };
    }

    public static string OccasionLabelVi(string occasion) => occasion switch
    {
        "study" => "đi học",
        "work" => "đi làm",
        "date" => "hẹn hò",
        "formal_event" => "dự tiệc / sự kiện trang trọng",
        "active" => "dã ngoại / vận động",
        "cultural" => "tham quan văn hóa / đền chùa",
        _ => "đi chơi"
    };

    public static object ToEnrichedPromptItem(OutfitItem item, DateOnly referenceDate)
    {
        int? daysSinceLastWorn = item.LastWornAt is { } lastWorn
            ? Math.Max(0, referenceDate.DayNumber - DateOnly.FromDateTime(lastWorn.UtcDateTime).DayNumber)
            : null;

        string? wearRecencyHint = daysSinceLastWorn switch
        {
            <= 2 => "just_worn",
            <= 6 => "recent",
            >= 30 => "underworn",
            null when item.WearCount == 0 => "underworn",
            _ => null
        };

        return new
        {
            item.ItemId,
            item.Name,
            item.Category,
            item.Subcategory,
            item.Colors,
            colorsVi = (item.Colors ?? [])
                .Select(c => WeeklyOutfitGuardrails.ColorToViMap.TryGetValue(c, out var vi) ? vi : c)
                .ToArray(),
            item.Pattern,
            item.Fit,
            item.Formality,
            item.WeatherWeight,
            item.Details,
            item.StyleTags,
            item.Occasions,
            isFavorite = item.IsFavorite == true ? (bool?)true : null,
            wearCount = item.WearCount,
            daysSinceLastWorn,
            wearRecencyHint
        };
    }

    public static object BuildWardrobeSummary(OutfitItem[] eligibleItems, DateOnly referenceDate)
    {
        var categoryCounts = eligibleItems
            .GroupBy(i => i.Category, StringComparer.Ordinal)
            .ToDictionary(g => g.Key, g => g.Count(), StringComparer.Ordinal);

        var outerwearWeights = eligibleItems
            .Where(i => i.Category == "outerwear" && !string.IsNullOrWhiteSpace(i.WeatherWeight))
            .Select(i => i.WeatherWeight!)
            .ToHashSet(StringComparer.Ordinal);

        var favoriteIds = eligibleItems
            .Where(i => i.IsFavorite == true)
            .Select(i => i.ItemId)
            .Take(10)
            .ToArray();

        var justWornIds = eligibleItems
            .Where(i => i.LastWornAt is { } lw &&
                        referenceDate.DayNumber - DateOnly.FromDateTime(lw.UtcDateTime).DayNumber <= 2)
            .Select(i => i.ItemId)
            .Take(10)
            .ToArray();

        var underwornIds = eligibleItems
            .Where(i => i.WearCount == 0 ||
                        (i.LastWornAt is { } lw &&
                         referenceDate.DayNumber - DateOnly.FromDateTime(lw.UtcDateTime).DayNumber >= 30))
            .Select(i => i.ItemId)
            .Take(10)
            .ToArray();

        var gaps = new List<string>(4);
        if (!categoryCounts.ContainsKey("outerwear"))
            gaps.Add("missing_outerwear");
        else if (!outerwearWeights.Contains("heavy"))
            gaps.Add("missing_heavy_outerwear");
        if (!categoryCounts.ContainsKey("shoes"))
            gaps.Add("missing_shoes");

        return new
        {
            totalEligible = eligibleItems.Length,
            categoryCounts,
            hasLightOuterwear = outerwearWeights.Contains("light"),
            hasMediumOuterwear = outerwearWeights.Contains("medium"),
            hasHeavyOuterwear = outerwearWeights.Contains("heavy"),
            favoriteIds,
            justWornIds,
            underwornIds,
            inventoryGaps = gaps
        };
    }

    public static object? BuildWeatherPromptObject(DailyWeatherSummary? weather)
    {
        if (weather is null) return null;
        return new
        {
            weather.TempMinC,
            weather.TempMaxC,
            diurnalSwingC = Math.Round(weather.TempMaxC - weather.TempMinC, 1),
            weather.PrecipitationProbability,
            weather.ConditionCode,
            weather.ConditionVi,
            weather.ApparentTempMinC,
            weather.ApparentTempMaxC,
            weather.WindSpeedMaxKmh,
            weather.UvIndexMax
        };
    }

    public static object BuildSeasonContext(DateOnly startDate, DateOnly? endDate, DateOnly today, string weatherMode)
    {
        var weekdayVi = startDate.DayOfWeek switch
        {
            DayOfWeek.Monday => "Thứ Hai",
            DayOfWeek.Tuesday => "Thứ Ba",
            DayOfWeek.Wednesday => "Thứ Tư",
            DayOfWeek.Thursday => "Thứ Năm",
            DayOfWeek.Friday => "Thứ Sáu",
            DayOfWeek.Saturday => "Thứ Bảy",
            _ => "Chủ nhật"
        };

        var effectiveEnd = endDate ?? startDate;
        var seasonVi = startDate.Month == effectiveEnd.Month
            ? $"tháng {startDate.Month}"
            : $"tháng {startDate.Month}-{effectiveEnd.Month}";

        return new
        {
            month = startDate.Month,
            seasonVi,
            weekdayVi,
            daysUntilStart = startDate.DayNumber - today.DayNumber,
            weatherMode
        };
    }
}
