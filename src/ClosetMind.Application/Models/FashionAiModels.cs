using System.ComponentModel.DataAnnotations;
using System.Text.Json.Serialization;

namespace ClosetMind.Application.Models;

public static class FashionAiTaxonomy
{
    public static readonly string[] LifeTags =
    [
        // 1. Coverage & Length (5)
        "mini_short",
        "midi_maxi",
        "cropped_or_open",
        "sheer_delicate",
        "modest_covered",
        // 2. Silhouette & Layering (5)
        "structured_tailored",
        "lounge_street_hoodie",
        "active_sportswear",
        "dressy_statement",
        "easy_layering",
        // 3. Weather, Rain & Fabric (5)
        "rain_friendly",
        "rain_sensitive",
        "breathable_hot",
        "wind_cold_shield",
        "sun_uv_shield",
        // 4. Footwear & Terrain (4)
        "walkable_comfort",
        "high_heels",
        "open_toe_beach",
        "closed_toe_formal",
        // 5. Gender Fit (3)
        "menswear",
        "womenswear",
        "unisex"
    ];

    public static readonly HashSet<string> LifeTagSet = new(LifeTags, StringComparer.Ordinal);

    public static readonly string[] CoreCategories =
        ["top", "pants", "skirt", "dress", "outerwear", "shoes"];

    public static readonly string[] RuleCategories =
        ["all", "top", "pants", "skirt", "dress", "outerwear", "shoes"];

    public static readonly string[] ColorCodes =
    [
        "black", "white", "gray", "beige", "brown", "red", "orange",
        "yellow", "green", "blue", "purple", "pink", "other"
    ];

    public static readonly string[] PatternCodes =
        ["solid", "striped", "plaid", "polka_dot", "floral", "graphic", "other"];

    public static readonly string[] RulePatternCodes =
        ["solid", "striped", "plaid", "polka_dot", "floral", "graphic", "other", "patterned"];

    public static readonly string[] FitCodes =
        ["slim", "regular", "relaxed", "oversized"];

    public static readonly string[] FormalityCodes =
        ["casual", "smart_casual", "formal"];

    public static readonly string[] WeatherWeightCodes =
        ["light", "medium", "heavy"];

    public static readonly string[] RuleFields =
        ["category", "colors", "pattern", "fit", "formality", "weatherWeight", "lifeTags", "keyword"];

    public static readonly string[] SoftFields =
        ["colors", "pattern", "fit", "formality", "weatherWeight", "lifeTags", "keyword"];

    public static readonly string[] OccasionCodes =
        ["study", "work", "casual", "date", "formal_event", "active", "cultural"];

    public static readonly string[] GenderPreferences =
        ["any", "men", "women"];

    private static readonly HashSet<string> CoreCategorySet = new(CoreCategories, StringComparer.Ordinal);
    private static readonly HashSet<string> ColorCodeSet = new(ColorCodes, StringComparer.Ordinal);
    private static readonly HashSet<string> RulePatternSet = new(RulePatternCodes, StringComparer.Ordinal);
    private static readonly HashSet<string> FitSet = new(FitCodes, StringComparer.Ordinal);
    private static readonly HashSet<string> FormalitySet = new(FormalityCodes, StringComparer.Ordinal);
    private static readonly HashSet<string> WeatherWeightSet = new(WeatherWeightCodes, StringComparer.Ordinal);
    public static readonly HashSet<string> OccasionSet = new(OccasionCodes, StringComparer.Ordinal);

    public static bool IsValidRuleValue(string field, string value) => field switch
    {
        "category" => CoreCategorySet.Contains(value),
        "colors" => ColorCodeSet.Contains(value),
        "pattern" => RulePatternSet.Contains(value),
        "fit" => FitSet.Contains(value),
        "formality" => FormalitySet.Contains(value),
        "weatherWeight" => WeatherWeightSet.Contains(value),
        "lifeTags" => LifeTagSet.Contains(value),
        "keyword" => !string.IsNullOrWhiteSpace(value) && value.Length <= 60,
        _ => false
    };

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
}

// --- Python Fashion AI Core wire contracts (matching ml/fashion_core/schemas.py) ---

public sealed record FashionAiEmbedRequest(
    string ItemId,
    string? ImageUrl,
    string? ImageBase64,
    string EnLabel);

public sealed record FashionAiEmbedResponse(
    string ItemId,
    string EmbeddingInt8Base64,
    double Scale,
    int Dim,
    string ModelVersion,
    string EmbedMode);

public sealed record FashionAiRule(
    string Mode,
    string Category,
    string Field,
    string Value);

public sealed record FashionAiSoftPreference(
    string Direction,
    string Field,
    string Value,
    double Weight = 0.06);

public sealed record FashionAiWeather(
    double TempMinC = 25.0,
    double TempMaxC = 30.0,
    int RainProb = 0,
    double UvMax = 5.0);

public sealed record FashionAiDayPlan(
    string DayLabel,
    string Occasion,
    FashionAiWeather Weather,
    FashionAiRule[] HardRules,
    string[] DressCodeColors,
    string? DressCodeName,
    FashionAiSoftPreference[] SoftPreferences,
    string StyleQueryEn,
    string[] PinnedItemIds,
    string GenderPreference = "any",
    string? StylePreset = null,
    [property: JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)] Dictionary<string, string>? SlotQueriesEn = null);

public sealed record FashionAiPlanningGoal(
    string Mode,
    string PackMode,
    List<string[]> ExcludedOutfits,
    bool Day2Rotation = false,
    int? SwapDayIndex = null,
    [property: JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)] Dictionary<int, string[]>? LockedDays = null,
    [property: JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)] string[]? PreferredPackedItemIds = null,
    int CandidatePoolSize = 12);

public sealed record FashionAiWardrobeItem(
    string Id,
    string Name,
    string Cat,
    string[] Colors,
    string? Pattern,
    string? Fit,
    string Formality,
    string WeatherWeight,
    string[] LifeTags,
    int LastWornDays,
    double StyleMemoryScore,
    string? EmbeddingInt8Base64,
    double? Scale,
    string? EnLabel,
    [property: JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)] string[]? Occasions = null);

public sealed record FashionAiRecommendRequest(
    FashionAiDayPlan[] Days,
    FashionAiPlanningGoal PlanningGoal,
    FashionAiWardrobeItem[] Wardrobe);

public sealed record FashionAiScoreBreakdown(
    double Cp,
    double Siglip,
    double Weather,
    double Memory,
    double Penalty,
    double Total,
    double Rules = 0);

public sealed record FashionAiOutfitCandidate(
    string[] ItemIds,
    string[] ItemNames,
    FashionAiScoreBreakdown Scores);

public sealed record FashionAiWeeklyDayResult(
    int DayIndex,
    string DayLabel,
    string Occasion,
    FashionAiWeather Weather,
    FashionAiOutfitCandidate? Outfit,
    FashionAiOutfitCandidate[]? Candidates = null);

public sealed record FashionAiTravelPlanResult(
    string[] CapsuleItemIds,
    string[] CapsuleItemNames,
    int TotalWearSlots,
    int SavedItemsCount,
    FashionAiWeeklyDayResult[] Days);

public sealed record FashionAiMissingItemCir(
    string TargetCategory,
    string Reason,
    string SuggestedQueryEn,
    string? QueryEmbeddingInt8Base64 = null,
    double? QueryScale = null);

public sealed record FashionAiRecommendResponse(
    string Status,
    string? Notice,
    string? SoftRelaxNote,
    string[] ConflictNotes,
    string Mode,
    FashionAiOutfitCandidate[] Outfits,
    FashionAiWeeklyDayResult[] Weekly,
    FashionAiTravelPlanResult? Travel,
    [property: JsonPropertyName("missingItemsCIR")] FashionAiMissingItemCir[] MissingItemsCIR);

// --- Public client DTOs ---

public sealed record MissingItemAlert(
    string TargetCategory,
    string Reason,
    string SuggestedQueryEn);

public sealed class GarmentEmbedRequest : IValidatableObject
{
    [Required, StringLength(128)]
    public string ItemId { get; init; } = "";

    [Required, StringLength(120)]
    public string Name { get; init; } = "";

    [Required, RegularExpression("^(top|pants|skirt|dress|shoes|outerwear|accessory|unknown)$")]
    public string Category { get; init; } = "";

    [StringLength(60)]
    public string? Subcategory { get; init; }

    [MaxLength(5)]
    public List<string> Colors { get; init; } = [];

    [RegularExpression("^(solid|striped|plaid|polka_dot|floral|graphic|other)$")]
    public string? Pattern { get; init; }

    [RegularExpression("^(slim|regular|relaxed|oversized)$")]
    public string? Fit { get; init; }

    [RegularExpression("^(casual|smart_casual|formal)$")]
    public string? Formality { get; init; }

    [RegularExpression("^(light|medium|heavy)$")]
    public string? WeatherWeight { get; init; }

    [MaxLength(6)]
    public List<string> Details { get; init; } = [];

    [MaxLength(5)]
    public List<string> StyleTags { get; init; } = [];

    [StringLength(1000)]
    public string? ImageUrl { get; init; }

    [StringLength(400)]
    public string? EnLabel { get; init; }

    [MaxLength(22)]
    public List<string>? LifeTags { get; init; }

    public bool RefreshMetadata { get; init; }

    public IEnumerable<ValidationResult> Validate(ValidationContext context)
    {
        if (Colors is not null && Colors.Any(c => !FashionAiTaxonomy.ColorCodes.Contains(c)))
            yield return new("Mã màu không hợp lệ.", [nameof(Colors)]);

        if (Details is not null && Details.Any(d => string.IsNullOrWhiteSpace(d) || d.Length > 60))
            yield return new("Chi tiết cần có nội dung, tối đa 60 ký tự.", [nameof(Details)]);

        if (StyleTags is not null && StyleTags.Any(t => string.IsNullOrWhiteSpace(t) || t.Length > 40))
            yield return new("Phong cách cần có nội dung, tối đa 40 ký tự.", [nameof(StyleTags)]);

        if (LifeTags is not null && LifeTags.Any(t => string.IsNullOrWhiteSpace(t) || !FashionAiTaxonomy.LifeTagSet.Contains(t)))
            yield return new("Nhãn đời sống (lifeTags) không nằm trong danh mục chuẩn.", [nameof(LifeTags)]);

        if (!string.IsNullOrWhiteSpace(ImageUrl))
        {
            var trimmed = ImageUrl.Trim();
            if (!Uri.TryCreate(trimmed, UriKind.Absolute, out var uri) ||
                !string.Equals(uri.Scheme, "https", StringComparison.OrdinalIgnoreCase) ||
                !string.Equals(uri.Host, "res.cloudinary.com", StringComparison.OrdinalIgnoreCase) ||
                !string.IsNullOrEmpty(uri.UserInfo) ||
                !uri.IsDefaultPort)
            {
                yield return new("Đường dẫn ảnh phải là URL HTTPS hợp lệ từ Cloudinary.", [nameof(ImageUrl)]);
            }
        }
    }
}

public sealed record GarmentEmbedResponse(
    string ItemId,
    bool Skipped,
    string? EnLabel = null,
    string[]? LifeTags = null,
    string? EmbeddingInt8Base64 = null,
    double? Scale = null,
    int? Dim = null,
    string? ModelVersion = null,
    string? EmbedMode = null);
