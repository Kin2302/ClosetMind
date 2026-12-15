using System.Text;
using System.Text.RegularExpressions;
using ClosetMind.Application.Models;

namespace ClosetMind.Application.Services;

/// <summary>
/// Grounded explanation fallback and style badge filter for FashionStylistPipeline.
/// </summary>
internal static class WeeklyOutfitGuardrails
{
    private static readonly string[] RawEnglishLeaks =
    [
        "smart_casual", "korean_soft", "old_money", "weatherweight", "weather_weight",
        "stylepreset", "style_preset", "polka_dot", "oversized", "relaxed", "regular", "slim",
        "striped", "plaid", "floral", "graphic", "textured", "casual", "formal",
        "outerwear", "accessory"
    ];

    public static string BuildGroundedExplanation(
        OutfitItem[] selected,
        string occasion,
        PlaybookPromptGuidance guidance,
        DailyWeatherSummary? weather)
    {
        var order = new Dictionary<string, int>(StringComparer.Ordinal)
        {
            ["dress"] = 0,
            ["top"] = 1,
            ["pants"] = 2,
            ["skirt"] = 3,
            ["outerwear"] = 4,
            ["shoes"] = 5,
            ["accessory"] = 6
        };
        var orderedNames = selected
            .OrderBy(i => order.GetValueOrDefault(i.Category, 9))
            .Select(i => i.Name.Trim())
            .Where(n => n.Length > 0)
            .ToArray();

        var occLabel = FashionAiTaxonomy.OccasionLabelVi(occasion);
        var comboText = orderedNames.Length switch
        {
            0 => "Bộ đồ đã chọn",
            1 => orderedNames[0],
            _ => $"{string.Join(" phối cùng ", orderedNames.Take(2))}{(orderedNames.Length > 2 ? $" và {string.Join(", ", orderedNames.Skip(2))}" : "")}"
        };

        var suffix = new List<string>(2);
        if (!string.Equals(guidance.StylePreset, "auto", StringComparison.OrdinalIgnoreCase) &&
            !string.IsNullOrWhiteSpace(guidance.LabelVi))
        {
            suffix.Add($"theo phong cách {guidance.LabelVi.ToLowerInvariant()}");
        }
        if (weather is not null && !string.IsNullOrWhiteSpace(weather.ConditionVi))
        {
            suffix.Add($"phù hợp thời tiết {weather.ConditionVi.ToLowerInvariant()} ({Math.Round(weather.TempMaxC)}°C)");
        }

        var tail = suffix.Count > 0 ? $" ({string.Join(", ", suffix)})" : "";
        return $"{comboText} tạo tổng thể hài hòa cho lịch {occLabel}{tail}.";
    }

    public static string[] FilterGroundedStyleBadges(
        string[] badges,
        OutfitItem[] selected,
        DailyWeatherSummary? weather)
    {
        if (badges.Length == 0) return badges;
        var hasOuterwear = selected.Any(i => i.Category == "outerwear");
        var isRainy = weather is not null &&
            (weather.ConditionCode.Contains("rain", StringComparison.OrdinalIgnoreCase) ||
             weather.ConditionCode.Contains("storm", StringComparison.OrdinalIgnoreCase) ||
             weather.PrecipitationProbability >= 40);

        return badges
            .Where(b =>
            {
                var lower = b.Normalize(NormalizationForm.FormC).ToLowerInvariant();
                if (RawEnglishLeaks.Any(leak => Regex.IsMatch(lower, $@"(?<!\p{{L}}){Regex.Escape(leak)}(?!\p{{L}})", RegexOptions.CultureInvariant)))
                    return false;
                if ((lower.Contains("mưa") || lower.Contains("nắng") || lower.Contains("thời tiết")) && weather is null)
                    return false;
                if (lower.Contains("mưa") && !isRainy)
                    return false;
                if ((lower.Contains("áo khoác") || lower.Contains("lớp khoác") || lower.Contains("layer")) && !hasOuterwear)
                    return false;
                return true;
            })
            .Take(3)
            .ToArray();
    }
}
