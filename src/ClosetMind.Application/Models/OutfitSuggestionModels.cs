using System.ComponentModel.DataAnnotations;

namespace ClosetMind.Application.Models;

public sealed class OutfitSuggestionRequest : IValidatableObject
{
    [Required, RegularExpression("^(study|work|casual|date|formal_event|active|cultural)$")]
    public string Occasion { get; init; } = "";

    [StringLength(500)]
    public string? Preferences { get; init; }

    [RegularExpression("^(auto|minimalist|smart_casual|korean_soft|streetwear|old_money)$")]
    public string? StylePreset { get; init; }

    public WeeklyLocation? Location { get; init; }

    [MaxLength(2)]
    public string[]? AnchorItemIds { get; init; }

    public StyleMemory? StyleMemory { get; init; }

    [Required, MinLength(1), MaxLength(200)]
    public List<OutfitItem> Items { get; init; } = [];

    [Required, MaxLength(30)]
    public List<string[]> ExcludedOutfits { get; init; } = [];

    public IEnumerable<ValidationResult> Validate(ValidationContext context)
    {
        if (Items is null) yield break;
        if (Items.Any(item => item is null))
        {
            yield return new("Danh sách chứa món rỗng.", [nameof(Items)]);
            yield break;
        }
        if (Items.Select(item => item.ItemId).Distinct(StringComparer.Ordinal).Count() != Items.Count)
        {
            yield return new("Mã món phải khác nhau.", [nameof(Items)]);
            yield break;
        }

        if (AnchorItemIds is { Length: > 0 })
        {
            if (AnchorItemIds.Any(id => string.IsNullOrWhiteSpace(id) || id.Length > 128) ||
                AnchorItemIds.Distinct(StringComparer.Ordinal).Count() != AnchorItemIds.Length)
            {
                yield return new("Danh sách món ghim không hợp lệ hoặc bị trùng.", [nameof(AnchorItemIds)]);
            }
            else
            {
                var validIds = Items
                    .Where(i => i.Category is not ("unknown" or "accessory"))
                    .Select(i => i.ItemId)
                    .ToHashSet(StringComparer.Ordinal);
                if (AnchorItemIds.Any(id => !validIds.Contains(id)))
                    yield return new("Món ghim không tồn tại trong tủ hoặc không thuộc nhóm phối đồ.", [nameof(AnchorItemIds)]);
            }
        }

        if (ExcludedOutfits is null || ExcludedOutfits.Count > 30) yield break;

        var itemsById = Items.ToDictionary(i => i.ItemId, StringComparer.Ordinal);
        var selections = new List<HashSet<string>>();
        foreach (var ids in ExcludedOutfits)
        {
            if (ids is null || ids.Length is < 1 or > 6 ||
                ids.Any(id => string.IsNullOrWhiteSpace(id) || id.Length > 128) ||
                ids.Distinct(StringComparer.Ordinal).Count() != ids.Length)
            {
                yield return new("Mỗi bộ loại trừ cần 1–6 mã món hợp lệ, không lặp, tối đa 128 ký tự/mã.", [nameof(ExcludedOutfits)]);
                continue;
            }

            if (ids.Any(id => !itemsById.TryGetValue(id, out var item) || item.Category is "unknown" or "accessory"))
            {
                yield return new("Bộ loại trừ phải dùng món hợp lệ trong tủ (không gồm phụ kiện).", [nameof(ExcludedOutfits)]);
                continue;
            }

            var selection = ids.ToHashSet(StringComparer.Ordinal);
            if (selections.Any(previous => previous.SetEquals(selection)))
                yield return new("Các bộ loại trừ phải khác tập món.", [nameof(ExcludedOutfits)]);
            else selections.Add(selection);
        }
    }
}

// Tên trường và mã danh mục khớp WardrobeCatalog của app Flutter.
public sealed class OutfitItem : IValidatableObject
{
    [Required, StringLength(128)]
    public string ItemId { get; init; } = "";

    [Required, StringLength(120)]
    public string Name { get; init; } = "";

    [Required, RegularExpression("^(top|pants|skirt|dress|shoes|outerwear|accessory|unknown)$")]
    public string Category { get; init; } = "";

    [StringLength(60)]
    public string? Subcategory { get; init; }

    [Required, MaxLength(5)]
    public List<string> Colors { get; init; } = [];

    [RegularExpression("^(solid|striped|plaid|polka_dot|floral|graphic|other)$")]
    public string? Pattern { get; init; }

    [RegularExpression("^(slim|regular|relaxed|oversized)$")]
    public string? Fit { get; init; }

    [RegularExpression("^(casual|smart_casual|formal)$")]
    public string? Formality { get; init; }

    [RegularExpression("^(light|medium|heavy)$")]
    public string? WeatherWeight { get; init; }

    [Required, MaxLength(6)]
    public List<string> Details { get; init; } = [];

    [Required, MaxLength(5)]
    public List<string> StyleTags { get; init; } = [];

    [Required, MaxLength(7)]
    public List<string> Occasions { get; init; } = [];

    public bool? IsFavorite { get; init; }

    [Range(0, 100000)]
    public int? WearCount { get; init; }

    public DateTimeOffset? LastWornAt { get; init; }

    [StringLength(400)]
    public string? EnLabel { get; init; }

    [MaxLength(22)]
    public List<string>? LifeTags { get; init; }

    [StringLength(2048)]
    public string? EmbeddingInt8Base64 { get; init; }

    public double? Scale { get; init; }

    public IEnumerable<ValidationResult> Validate(ValidationContext context)
    {
        string[] colors = ["black", "white", "gray", "beige", "brown", "red", "orange", "yellow", "green", "blue", "purple", "pink", "other"];
        if (Colors is not null && Colors.Any(color => !colors.Contains(color)))
            yield return new("Mã màu không hợp lệ.", [nameof(Colors)]);
        if (Occasions is not null && Occasions.Any(value => value is not ("study" or "work" or "casual" or "date" or "formal_event" or "active" or "cultural")))
            yield return new("Mã dịp mặc không hợp lệ.", [nameof(Occasions)]);
        if (Details is not null && Details.Any(value => string.IsNullOrWhiteSpace(value) || value.Length > 60))
            yield return new("Chi tiết cần có nội dung, tối đa 60 ký tự.", [nameof(Details)]);
        if (StyleTags is not null && StyleTags.Any(value => string.IsNullOrWhiteSpace(value) || value.Length > 40))
            yield return new("Phong cách cần có nội dung, tối đa 40 ký tự.", [nameof(StyleTags)]);
        if (LifeTags is not null && LifeTags.Any(tag => string.IsNullOrWhiteSpace(tag) || !FashionAiTaxonomy.LifeTagSet.Contains(tag)))
            yield return new("Nhãn đời sống (lifeTags) không hợp lệ.", [nameof(LifeTags)]);
        if (Scale is not null && (!double.IsFinite(Scale.Value) || Scale.Value <= 0))
            yield return new("Hệ số scale vector không hợp lệ.", [nameof(Scale)]);
    }
}

public sealed class StyleMemory : IValidatableObject
{
    private static readonly string[] ColorCodes =
    [
        "black", "white", "gray", "beige", "brown", "red", "orange",
        "yellow", "green", "blue", "purple", "pink", "other"
    ];

    [MaxLength(10)]
    public List<string[]> LikedOutfits { get; init; } = [];

    [MaxLength(10)]
    public List<string> PreferredStyleTags { get; init; } = [];

    [MaxLength(5)]
    public List<string> PreferredColors { get; init; } = [];

    [MaxLength(20)]
    public List<string> AvoidedItemIds { get; init; } = [];

    [RegularExpression("^(any|men|women)$")]
    public string? GenderPreference { get; init; }

    public IEnumerable<ValidationResult> Validate(ValidationContext context)
    {
        if (LikedOutfits is not null)
        {
            foreach (var ids in LikedOutfits)
            {
                if (ids is null || ids.Length is < 2 or > 6 ||
                    ids.Any(id => string.IsNullOrWhiteSpace(id) || id.Length > 128) ||
                    ids.Distinct(StringComparer.Ordinal).Count() != ids.Length)
                {
                    yield return new("Mỗi bộ đã thích cần 2–6 mã món hợp lệ, không lặp, tối đa 128 ký tự/mã.", [nameof(LikedOutfits)]);
                    break;
                }
            }
        }

        if (PreferredStyleTags is not null && PreferredStyleTags.Any(tag => string.IsNullOrWhiteSpace(tag) || tag.Length > 40))
            yield return new("Phong cách ưa thích cần có nội dung, tối đa 40 ký tự.", [nameof(PreferredStyleTags)]);

        if (PreferredColors is not null && PreferredColors.Any(color => !ColorCodes.Contains(color)))
            yield return new("Mã màu ưa thích không hợp lệ.", [nameof(PreferredColors)]);

        if (AvoidedItemIds is not null && AvoidedItemIds.Any(id => string.IsNullOrWhiteSpace(id) || id.Length > 128))
            yield return new("Mã món hạn chế cần hợp lệ, tối đa 128 ký tự.", [nameof(AvoidedItemIds)]);
    }
}

public sealed record OutfitSuggestion(string[] ItemIds, string Explanation, string[] StyleBadges);

public sealed record OutfitSuggestionResponse(
    OutfitSuggestion[] Outfits,
    string Status = "ok",
    string? Notice = null,
    string[]? Understood = null,
    MissingItemAlert[]? MissingItems = null);
