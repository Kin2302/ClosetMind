using System.ComponentModel.DataAnnotations;

namespace ClosetMind.Api.Models;

public sealed class OutfitSuggestionRequest : IValidatableObject
{
    [Required, RegularExpression("^(study|work|casual)$")]
    public string Occasion { get; init; } = "";

    [StringLength(500)]
    public string? Preferences { get; init; }

    [Required, MinLength(1), MaxLength(200)]
    public List<OutfitItem> Items { get; init; } = [];

    public IEnumerable<ValidationResult> Validate(ValidationContext context)
    {
        if (Items is null) yield break;
        if (Items.Any(item => item is null))
            yield return new("Danh sách chứa món rỗng.", [nameof(Items)]);
        else if (Items.Select(item => item.ItemId).Distinct(StringComparer.Ordinal).Count() != Items.Count)
            yield return new("Mã món phải khác nhau.", [nameof(Items)]);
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

    [Required, MaxLength(6)]
    public List<string> Details { get; init; } = [];

    [Required, MaxLength(5)]
    public List<string> StyleTags { get; init; } = [];

    [Required, MaxLength(3)]
    public List<string> Occasions { get; init; } = [];

    public IEnumerable<ValidationResult> Validate(ValidationContext context)
    {
        string[] colors = ["black", "white", "gray", "beige", "brown", "red", "orange", "yellow", "green", "blue", "purple", "pink", "other"];
        if (Colors is not null && Colors.Any(color => !colors.Contains(color)))
            yield return new("Mã màu không hợp lệ.", [nameof(Colors)]);
        if (Occasions is not null && Occasions.Any(value => value is not ("study" or "work" or "casual")))
            yield return new("Mã dịp mặc không hợp lệ.", [nameof(Occasions)]);
        if (Details is not null && Details.Any(value => string.IsNullOrWhiteSpace(value) || value.Length > 60))
            yield return new("Chi tiết cần có nội dung, tối đa 60 ký tự.", [nameof(Details)]);
        if (StyleTags is not null && StyleTags.Any(value => string.IsNullOrWhiteSpace(value) || value.Length > 40))
            yield return new("Phong cách cần có nội dung, tối đa 40 ký tự.", [nameof(StyleTags)]);
    }
}

public sealed record OutfitSuggestionResponse(string[] ItemIds, string Explanation);
