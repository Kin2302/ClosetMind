using System.Text;
using System.Text.RegularExpressions;
using ClosetMind.Application.Models;

namespace ClosetMind.Application.Services;

internal enum GenderIntent
{
    Any,
    Men,
    Women
}

/// <summary>
/// Deterministic gender-filtering and factual grounding guardrails for WeeklyOutfitService.
/// </summary>
internal static partial class WeeklyOutfitGuardrails
{
    internal static IReadOnlyDictionary<string, string> ColorToViMap => ColorToVi;

    private static readonly Dictionary<string, string> ColorToVi = new(StringComparer.OrdinalIgnoreCase)
    {
        ["black"] = "đen",
        ["white"] = "trắng",
        ["gray"] = "xám",
        ["beige"] = "be",
        ["brown"] = "nâu",
        ["red"] = "đỏ",
        ["orange"] = "cam",
        ["yellow"] = "vàng",
        ["green"] = "xanh lá",
        ["blue"] = "xanh dương",
        ["purple"] = "tím",
        ["pink"] = "hồng",
        ["other"] = "khác"
    };

    private static readonly string[] RawEnglishLeaks =
    [
        "smart_casual", "korean_soft", "old_money", "weatherweight", "weather_weight",
        "stylepreset", "style_preset", "polka_dot", "oversized", "relaxed", "regular", "slim",
        "striped", "plaid", "floral", "graphic", "textured", "casual", "formal",
        "outerwear", "accessory"
    ];

    private static readonly string[] FabricatedClaimPhrases =
    [
        "chống nước", "thấm nước", "thoáng mát", "tôn dáng", "vừa người"
    ];

    private static readonly (string Phrase, string Code)[] MultiWordColorTokens =
    [
        ("xanh lá", "green"), ("xanh rêu", "green"), ("xanh olive", "green"),
        ("xanh dương", "blue"), ("xanh navy", "blue"), ("xanh chàm", "blue"),
        ("xám than", "gray"), ("trắng kem", "white"), ("hồng phấn", "pink"), ("nâu bò", "brown")
    ];

    private static readonly (string Token, string Code)[] SingleWordColorTokens =
    [
        ("đen", "black"), ("trắng", "white"), ("xám", "gray"), ("be", "beige"),
        ("kem", "beige"), ("nâu", "brown"), ("đỏ", "red"), ("cam", "orange"),
        ("vàng", "yellow"), ("tím", "purple"), ("hồng", "pink"), ("rêu", "green"),
        ("navy", "blue"), ("chàm", "blue")
    ];

    private static readonly (string Marker, string[] Categories, string[] TextHints)[] SubtypeRules =
    [
        ("áo thun", ["top"], ["thun", "tee", "t-shirt"]),
        ("sơ mi", ["top"], ["sơ mi", "oxford", "shirt"]),
        ("polo", ["top"], ["polo"]),
        ("hoodie", ["top", "outerwear"], ["hoodie"]),
        ("áo len", ["top", "outerwear"], ["len", "knit", "sweater"]),
        ("cổ lọ", ["top"], ["cổ lọ", "turtleneck"]),
        ("blouse", ["top"], ["blouse"]),
        ("quần tây", ["pants"], ["tây", "trousers", "slacks"]),
        ("quần kaki", ["pants"], ["kaki", "khaki", "chinos"]),
        ("chinos", ["pants"], ["chinos", "kaki"]),
        ("quần jeans", ["pants"], ["jeans", "jean", "denim"]),
        ("quần short", ["pants"], ["short", "shorts"]),
        ("sneaker", ["shoes"], ["sneaker"]),
        ("loafer", ["shoes"], ["loafer", "giày lười"]),
        ("giày lười", ["shoes"], ["giày lười", "loafer"]),
        ("blazer", ["outerwear"], ["blazer"]),
        ("trench coat", ["outerwear"], ["trench"]),
        ("cardigan", ["outerwear"], ["cardigan"]),
        ("bomber", ["outerwear"], ["bomber"])
    ];

    [GeneratedRegex(@"(?:việt\s+nam|miền\s+nam|phía\s+nam|đông\s+nam|tây\s+nam|quảng\s+nam|hà\s+nam|nam\s+định|nam\s+bộ|nam\s+từ\s+liêm|nam\s+trung\s+bộ)", RegexOptions.CultureInvariant)]
    private static partial Regex GeoNamRegex();

    [GeneratedRegex(@"(?:không|ko|k|tránh|đừng|bỏ)\s+(?:\p{L}+\s+){0,2}?(?:đồ\s+)?nữ(?=$|[^\p{L}])", RegexOptions.CultureInvariant)]
    private static partial Regex NegatedWomenRegex();

    [GeneratedRegex(@"(?:không|ko|k|tránh|đừng|bỏ)\s+(?:\p{L}+\s+){0,2}?(?:đồ\s+)?nam(?=$|[^\p{L}])", RegexOptions.CultureInvariant)]
    private static partial Regex NegatedMenRegex();

    [GeneratedRegex(@"(?:(?<!\p{L})(?:nam|nam\s+giới|nam\s+tính|menswear|for\s+men|men\s+only|men's)(?!\p{L})|(?:do|cho|trang\s+phuc|quan\s+ao|phong\s+cach|bo|set|phoi|mac|chon|danh\s+cho|chi)\s+(?:do\s+)?(?:cho\s+)?nam(?=$|[^\p{L}]))", RegexOptions.CultureInvariant)]
    private static partial Regex PositiveMenRegex();

    [GeneratedRegex(@"(?:(?<!\p{L})(?:nữ|nữ\s+giới|nữ\s+tính|womenswear|for\s+women|women\s+only|women's|female|feminine)(?!\p{L})|(?:do|cho|trang\s+phuc|quan\s+ao|phong\s+cach|bo|set|phoi|mac|chon|danh\s+cho|chi)\s+(?:do\s+)?(?:cho\s+)?nu(?=$|[^\p{L}]))", RegexOptions.CultureInvariant)]
    private static partial Regex PositiveWomenRegex();

    [GeneratedRegex(@"(?<!\p{L})(?:nữ|nữ\s+tính|women|female|feminine|blouse|váy|đầm|áo\s+kiểu|hai\s+dây|áo\s+yếm|croptop|crop\s+top|babydoll|peplum|camisole|bodysuit|jumpsuit|cổ\s+nơ|bèo\s+nhún|tay\s+bồng|trễ\s+vai|hở\s+vai|cúp\s+ngực|cao\s+gót|gót\s+nhọn|gót\s+vuông|búp\s+bê|mary\s+jane|slingback|heels|stiletto|pumps)(?!\p{L})", RegexOptions.CultureInvariant)]
    private static partial Regex WomenItemMarkersRegex();

    [GeneratedRegex(@"(?<!\p{L})(?:nam|nam\s+tính|(?<!(?:màu|vải|gốm|sứ|tráng)\s+)men|mens|menswear|male|masculine|cà\s+vạt|cravat)(?!\p{L})", RegexOptions.CultureInvariant)]
    private static partial Regex MenItemMarkersRegex();

    [GeneratedRegex(@"(?:không|chưa|khỏi)\s+(?:cần|kèm|dùng|mặc|mang|phối|khoác)\s+[^,.;]+", RegexOptions.CultureInvariant)]
    private static partial Regex NegatedPhraseRegex();

    [GeneratedRegex(@"(?<!\p{L})(?:thứ\s+(?:hai|ba|tư|năm|sáu|bảy|2|3|4|5|6|7)|chủ\s+nhật)(?!\p{L})|\b\d{1,2}/\d{1,2}\b", RegexOptions.CultureInvariant)]
    private static partial Regex WeekdayOrDateRegex();

    [GeneratedRegex(@"(?<!\p{L})(?<noun>áo\s+khoác|blazer|cardigan|bomber|trench\s+coat|chân\s+váy|váy\s+liền|váy|đầm|áo|quần|giày|sneaker|loafer|túi\s+xách|túi\s+tote|túi\s+đeo\s+chéo)(?!\p{L})(?<tail>[^,.;]*)", RegexOptions.CultureInvariant)]
    private static partial Regex SlotPhraseRegex();

    [GeneratedRegex(@"\b(?:phối|cùng|với|và|kết\s+hợp|thêm|khoác|cho|đi|tạo|nên)\b|(?<!\p{L})(?:áo\s+khoác|blazer|cardigan|bomber|trench\s+coat|chân\s+váy|váy\s+liền|váy|đầm|áo|quần|giày|sneaker|loafer|túi\s+xách|túi\s+tote|túi\s+đeo\s+chéo)(?!\p{L})", RegexOptions.CultureInvariant)]
    private static partial Regex SlotBoundaryRegex();

    public static GenderIntent DetectGenderIntent(string? note)
    {
        if (string.IsNullOrWhiteSpace(note)) return GenderIntent.Any;

        var normalized = GeoNamRegex().Replace(note.Normalize(NormalizationForm.FormC).ToLowerInvariant(), " ");
        var wantsMen = false;
        var wantsWomen = false;

        if (NegatedWomenRegex().IsMatch(normalized))
        {
            wantsMen = true;
            normalized = NegatedWomenRegex().Replace(normalized, " ");
        }
        if (NegatedMenRegex().IsMatch(normalized))
        {
            wantsWomen = true;
            normalized = NegatedMenRegex().Replace(normalized, " ");
        }

        if (PositiveMenRegex().IsMatch(normalized)) wantsMen = true;
        if (PositiveWomenRegex().IsMatch(normalized)) wantsWomen = true;

        return (wantsMen, wantsWomen) switch
        {
            (true, false) => GenderIntent.Men,
            (false, true) => GenderIntent.Women,
            _ => GenderIntent.Any
        };
    }

    public static OutfitItem[] FilterEligibleItems(OutfitItem[] items, GenderIntent intent) =>
        intent == GenderIntent.Any
            ? items
            : items.Where(item => IsCompatibleWithGender(item, intent)).ToArray();

    public static bool IsCompatibleWithGender(OutfitItem item, GenderIntent intent)
    {
        if (intent == GenderIntent.Any) return true;

        var metadata = string.Join(
            " ",
            new[] { item.Name, item.Subcategory ?? "" }
                .Concat(item.StyleTags ?? [])
                .Concat(item.Details ?? []))
            .Normalize(NormalizationForm.FormC)
            .ToLowerInvariant();

        if (intent == GenderIntent.Men)
        {
            if (item.Category is "skirt" or "dress") return false;
            if (item.ItemId.StartsWith("sample_w_", StringComparison.OrdinalIgnoreCase)) return false;
            return !WomenItemMarkersRegex().IsMatch(metadata);
        }

        if (item.ItemId.StartsWith("sample_m_", StringComparison.OrdinalIgnoreCase)) return false;
        var cleanedMeta = GeoNamRegex().Replace(metadata, " ");
        return !MenItemMarkersRegex().IsMatch(cleanedMeta);
    }

    public static string? GenderConstraintLabel(GenderIntent intent) => intent switch
    {
        GenderIntent.Men => "men",
        GenderIntent.Women => "women",
        _ => null
    };

    public static object ToPromptItem(OutfitItem item) => new
    {
        item.ItemId,
        item.Name,
        item.Category,
        item.Subcategory,
        item.Colors,
        colorsVi = (item.Colors ?? [])
            .Select(c => ColorToVi.TryGetValue(c, out var vi) ? vi : c)
            .ToArray(),
        item.Pattern,
        item.Fit,
        item.Formality,
        item.WeatherWeight,
        item.Details,
        item.StyleTags,
        item.Occasions
    };

    public static bool ContainsWeekdayOrDateReference(string? explanation) =>
        !string.IsNullOrWhiteSpace(explanation) &&
        WeekdayOrDateRegex().IsMatch(explanation.Normalize(NormalizationForm.FormC).ToLowerInvariant());

    public static string EnsureGroundedExplanation(
        string explanation,
        OutfitItem[] selected,
        string occasion,
        PlaybookPromptGuidance guidance,
        DailyWeatherSummary? weather) =>
        IsExplanationGrounded(explanation, selected, weather)
            ? explanation
            : BuildGroundedExplanation(selected, occasion, guidance, weather);

    public static bool IsExplanationGrounded(
        string? explanation,
        OutfitItem[] selected,
        DailyWeatherSummary? weather)
    {
        if (string.IsNullOrWhiteSpace(explanation) || selected.Length == 0)
            return false;

        var lower = explanation.Normalize(NormalizationForm.FormC).ToLowerInvariant();

        foreach (var leak in RawEnglishLeaks)
        {
            if (Regex.IsMatch(lower, $@"(?<!\p{{L}}){Regex.Escape(leak)}(?!\p{{L}})", RegexOptions.CultureInvariant))
                return false;
        }

        var selectedMetaLower = string.Join(
            " ",
            selected.SelectMany(i => new[] { i.Name }.Concat(i.Details ?? []).Concat(i.StyleTags ?? [])))
            .Normalize(NormalizationForm.FormC)
            .ToLowerInvariant();
        foreach (var claim in FabricatedClaimPhrases)
        {
            if (ContainsWord(lower, claim) && !selectedMetaLower.Contains(claim, StringComparison.Ordinal))
                return false;
        }

        if (weather is null &&
            Regex.IsMatch(lower, @"(?:trời\s+mưa|mưa\s+rào|trời\s+nắng|nhiều\s+mây|trời\s+quang|°c)", RegexOptions.CultureInvariant))
        {
            return false;
        }

        var positive = NegatedPhraseRegex().Replace(lower, " ");
        var categories = selected.Select(i => i.Category).ToHashSet(StringComparer.Ordinal);

        if (!categories.Contains("skirt") && ContainsWord(positive, "chân váy"))
            return false;
        if (!categories.Contains("dress") && !categories.Contains("skirt") &&
            (ContainsWord(positive, "váy liền") || ContainsWord(positive, "váy") || ContainsWord(positive, "đầm")))
            return false;
        if (!categories.Contains("outerwear") &&
            (ContainsWord(positive, "áo khoác") || ContainsWord(positive, "blazer") ||
             ContainsWord(positive, "trench coat") || ContainsWord(positive, "cardigan") ||
             ContainsWord(positive, "bomber")))
            return false;
        if (!categories.Contains("shoes") &&
            (ContainsWord(positive, "giày") || ContainsWord(positive, "sneaker") ||
             ContainsWord(positive, "loafer") || ContainsWord(positive, "cao gót")))
            return false;
        if (!categories.Contains("accessory") &&
            (ContainsWord(positive, "túi xách") || ContainsWord(positive, "túi tote") ||
             ContainsWord(positive, "túi đeo chéo") || ContainsWord(positive, "phụ kiện")))
            return false;

        foreach (var (marker, allowedCats, hints) in SubtypeRules)
        {
            if (!ContainsWord(positive, marker)) continue;
            var matchesAny = selected.Any(item =>
            {
                if (!allowedCats.Contains(item.Category)) return false;
                var text = $"{item.Name} {item.Subcategory} {string.Join(" ", item.Details ?? [])}"
                    .Normalize(NormalizationForm.FormC)
                    .ToLowerInvariant();
                return hints.Any(h => text.Contains(h, StringComparison.Ordinal));
            });
            if (!matchesAny) return false;
        }

        var itemColorSets = selected.Select(ExtractItemColorCodes).ToArray();
        var allItemsHaveKnownColors = itemColorSets.All(set => set.Count > 0);
        if (allItemsHaveKnownColors)
        {
            var outfitAllowedColors = itemColorSets.SelectMany(x => x).ToHashSet(StringComparer.Ordinal);
            foreach (var mentionedColor in ExtractColorsFromText(positive))
            {
                if (!ColorMatches(mentionedColor, outfitAllowedColors))
                    return false;
            }
        }

        foreach (Match match in SlotPhraseRegex().Matches(positive))
        {
            var noun = match.Groups["noun"].Value;
            var tail = match.Groups["tail"].Value;
            var boundary = SlotBoundaryRegex().Match(tail);
            if (boundary.Success)
                tail = tail[..boundary.Index];

            var slotCategory = noun switch
            {
                "áo khoác" or "blazer" or "cardigan" or "bomber" or "trench coat" => "outerwear",
                "áo" => "top",
                "quần" => "pants",
                "chân váy" => "skirt",
                "váy liền" or "váy" or "đầm" => categories.Contains("dress") ? "dress" : "skirt",
                "giày" or "sneaker" or "loafer" => "shoes",
                _ => "accessory"
            };

            var slotItems = selected.Where(i => i.Category == slotCategory).ToArray();
            if (slotItems.Length == 0) continue;

            var slotColors = slotItems.SelectMany(ExtractItemColorCodes).ToHashSet(StringComparer.Ordinal);
            if (slotColors.Count == 0) continue;

            foreach (var color in ExtractColorsFromText(tail))
            {
                if (!ColorMatches(color, slotColors))
                    return false;
            }
        }

        return true;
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

        var occLabel = WardrobeContextBuilder.OccasionLabelVi(occasion);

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

    private static bool ContainsWord(string text, string phrase) =>
        Regex.IsMatch(text, $@"(?<!\p{{L}}){Regex.Escape(phrase)}(?!\p{{L}})", RegexOptions.CultureInvariant);

    private static HashSet<string> ExtractItemColorCodes(OutfitItem item)
    {
        var codes = (item.Colors ?? [])
            .Where(c => !string.IsNullOrWhiteSpace(c) && !string.Equals(c, "other", StringComparison.OrdinalIgnoreCase))
            .Select(c => c.Trim().ToLowerInvariant())
            .ToHashSet(StringComparer.Ordinal);

        var text = $"{item.Name} {string.Join(" ", item.Details ?? [])}"
            .Normalize(NormalizationForm.FormC)
            .ToLowerInvariant();
        foreach (var implied in ExtractColorsFromText(text))
        {
            if (implied != "blue|green")
                codes.Add(implied);
        }

        return codes;
    }

    private static bool ColorMatches(string mentioned, HashSet<string> allowed) =>
        mentioned == "blue|green"
            ? allowed.Contains("blue") || allowed.Contains("green")
            : allowed.Contains(mentioned);

    private static HashSet<string> ExtractColorsFromText(string lowerText)
    {
        var result = new HashSet<string>(StringComparer.Ordinal);
        var remaining = lowerText;

        foreach (var (phrase, code) in MultiWordColorTokens)
        {
            if (ContainsWord(remaining, phrase))
            {
                result.Add(code);
                remaining = Regex.Replace(remaining, $@"(?<!\p{{L}}){Regex.Escape(phrase)}(?!\p{{L}})", " ", RegexOptions.CultureInvariant);
            }
        }

        foreach (var (token, code) in SingleWordColorTokens)
        {
            if (ContainsWord(remaining, token))
                result.Add(code);
        }

        if (ContainsWord(remaining, "xanh"))
        {
            result.Add("blue|green");
        }

        return result;
    }
}
