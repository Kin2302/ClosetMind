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
        "smart_casual", "smart casual", "korean_soft", "old_money", "weatherweight", "weather_weight",
        "stylepreset", "style_preset", "polka_dot", "oversized", "relaxed", "regular", "slim",
        "solid", "striped", "plaid", "floral", "graphic", "textured", "casual", "formal",
        "outerwear", "accessory", "date", "work", "study", "party"
    ];

    private static readonly (string Pattern, string Replacement)[] EnglishPhraseReplacements =
    [
        (@"(?<!\p{L})smart[\s_]+casual(?!\p{L})", "lịch sự năng động"),
        (@"(?<!\p{L})old[\s_]+money(?!\p{L})", "thanh lịch cổ điển"),
        (@"(?<!\p{L})korean[\s_]+soft(?!\p{L})", "nhẹ nhàng Hàn Quốc"),
        (@"(?<!\p{L})polka[\s_]+dot(?!\p{L})", "chấm bi"),
        (@"(?<!\p{L})fit\s+oversized(?!\p{L})", "phom rộng"),
        (@"(?<!\p{L})fit\s+relaxed(?!\p{L})", "phom thoải mái"),
        (@"(?<!\p{L})fit\s+regular(?!\p{L})", "phom vừa vặn"),
        (@"(?<!\p{L})fit\s+slim(?!\p{L})", "phom ôm gọn"),
        (@"(?<!\p{L})tông\s+solid(?!\p{L})", "màu trơn"),
        (@"(?<!\p{L})phong\s+cách\s+casual(?!\p{L})", "phong cách thường ngày"),
        (@"(?<!\p{L})phong\s+cách\s+formal(?!\p{L})", "phong cách trang trọng"),
        (@"(?<!\p{L})oversized(?!\p{L})", "phom rộng"),
        (@"(?<!\p{L})relaxed(?!\p{L})", "thoải mái"),
        (@"(?<!\p{L})regular(?!\p{L})", "vừa vặn"),
        (@"(?<!\p{L})slim(?!\p{L})", "ôm gọn"),
        (@"(?<!\p{L})solid(?!\p{L})", "trơn"),
        (@"(?<!\p{L})striped(?!\p{L})", "kẻ sọc"),
        (@"(?<!\p{L})plaid(?!\p{L})", "kẻ caro"),
        (@"(?<!\p{L})floral(?!\p{L})", "họa tiết hoa"),
        (@"(?<!\p{L})graphic(?!\p{L})", "in họa tiết"),
        (@"(?<!\p{L})casual(?!\p{L})", "thường ngày"),
        (@"(?<!\p{L})formal(?!\p{L})", "trang trọng"),
        (@"(?<!\p{L})fit(?!\p{L})", "phom"),
    ];

    private static readonly Dictionary<string, string> UnderstoodChipTranslations = new(StringComparer.OrdinalIgnoreCase)
    {
        ["work"] = "Đi làm",
        ["study"] = "Đi học",
        ["casual"] = "Thường ngày",
        ["date"] = "Hẹn hò",
        ["party"] = "Dự tiệc",
        ["sport"] = "Thể thao",
        ["beach"] = "Đi biển",
        ["cultural"] = "Trang nghiêm",
        ["travel"] = "Du lịch",
        ["smart_casual"] = "Lịch sự năng động",
        ["smart casual"] = "Lịch sự năng động",
        ["minimalist"] = "Tối giản",
        ["streetwear"] = "Đường phố",
        ["korean_soft"] = "Nhẹ nhàng Hàn Quốc",
        ["old_money"] = "Thanh lịch cổ điển",
    };

    public static string[] SanitizeUnderstoodChips(IEnumerable<string> chips)
    {
        var seen = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        var result = new List<string>(6);
        foreach (var raw in chips)
        {
            if (string.IsNullOrWhiteSpace(raw))
                continue;
            var trimmed = raw.Trim();
            var translated = UnderstoodChipTranslations.TryGetValue(trimmed, out var mapped)
                ? mapped
                : ReplaceEnglishTokens(trimmed);
            translated = Regex.Replace(translated, @"\s{2,}", " ").Trim();
            if (translated.Length == 0 || !seen.Add(translated))
                continue;
            result.Add(translated);
            if (result.Count >= 6)
                break;
        }
        return result.ToArray();
    }

    public static string SanitizeExplanation(
        string? rawExplanation,
        OutfitItem[] selected,
        string occasion,
        PlaybookPromptGuidance guidance,
        DailyWeatherSummary? weather)
    {
        if (string.IsNullOrWhiteSpace(rawExplanation) || rawExplanation.Trim().Length > 1000)
            return BuildGroundedExplanation(selected, occasion, guidance, weather);

        var cleaned = ReplaceEnglishTokens(rawExplanation.Trim().Normalize(NormalizationForm.FormC));
        cleaned = Regex.Replace(cleaned, @"\s{2,}", " ").Trim();

        if (string.IsNullOrWhiteSpace(cleaned) ||
            RawEnglishLeaks.Any(leak => Regex.IsMatch(
                cleaned.ToLowerInvariant(),
                $@"(?<!\p{{L}}){Regex.Escape(leak)}(?!\p{{L}})",
                RegexOptions.CultureInvariant)))
        {
            return BuildGroundedExplanation(selected, occasion, guidance, weather);
        }

        return cleaned;
    }

    private static string ReplaceEnglishTokens(string input)
    {
        var text = input;
        foreach (var (pattern, replacement) in EnglishPhraseReplacements)
            text = Regex.Replace(text, pattern, replacement, RegexOptions.IgnoreCase | RegexOptions.CultureInvariant);
        return text;
    }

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
