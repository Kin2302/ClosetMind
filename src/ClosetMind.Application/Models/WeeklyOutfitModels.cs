using System.ComponentModel.DataAnnotations;
using System.Text.Json.Serialization;

namespace ClosetMind.Application.Models;

public sealed class WeeklyLocation
{
    [Range(-90, 90)]
    public double Latitude { get; init; }

    [Range(-180, 180)]
    public double Longitude { get; init; }
}

public sealed class WeeklyDayInput : IValidatableObject
{
    public DateOnly Date { get; init; }

    [Required, RegularExpression("^(study|work|casual|date|formal_event|active|cultural)$")]
    public string Occasion { get; init; } = "";

    [StringLength(120)]
    public string? Note { get; init; }

    [MaxLength(2)]
    public string[]? AnchorItemIds { get; init; }

    public IEnumerable<ValidationResult> Validate(ValidationContext context)
    {
        if (Date == default)
            yield return new("Ngày trong lịch không hợp lệ.", [nameof(Date)]);

        if (AnchorItemIds is { Length: > 0 } &&
            (AnchorItemIds.Any(id => string.IsNullOrWhiteSpace(id) || id.Length > 128) ||
             AnchorItemIds.Distinct(StringComparer.Ordinal).Count() != AnchorItemIds.Length))
        {
            yield return new("Danh sách món ghim cho ngày không hợp lệ hoặc bị trùng.", [nameof(AnchorItemIds)]);
        }
    }
}

public sealed class WeeklyOutfitRequest : IValidatableObject
{
    [Required, MinLength(3), MaxLength(7)]
    public List<WeeklyDayInput> Days { get; init; } = [];

    public WeeklyLocation? Location { get; init; }

    [RegularExpression("^(auto|minimalist|smart_casual|korean_soft|streetwear|old_money)$")]
    public string? StylePreset { get; init; }

    public StyleMemory? StyleMemory { get; init; }

    [Required, MinLength(1), MaxLength(200)]
    public List<OutfitItem> Items { get; init; } = [];

    public IEnumerable<ValidationResult> Validate(ValidationContext context)
    {
        if (Days is not null)
        {
            if (Days.Any(day => day is null))
            {
                yield return new("Danh sách ngày chứa phần tử rỗng.", [nameof(Days)]);
            }
            else if (Days.Count >= 2)
            {
                for (var i = 1; i < Days.Count; i++)
                {
                    if (Days[i].Date <= Days[i - 1].Date)
                    {
                        yield return new("Các ngày trong lịch phải khác nhau và theo thứ tự tăng dần.", [nameof(Days)]);
                        break;
                    }
                }
                if (Days[^1].Date.DayNumber - Days[0].Date.DayNumber > 13)
                    yield return new("Khoảng thời gian lịch tuần không vượt quá 14 ngày.", [nameof(Days)]);
            }
        }

        if (Items is null) yield break;
        if (Items.Any(item => item is null))
            yield return new("Danh sách chứa món rỗng.", [nameof(Items)]);
        else if (Items.Select(item => item.ItemId).Distinct(StringComparer.Ordinal).Count() != Items.Count)
            yield return new("Mã món phải khác nhau.", [nameof(Items)]);
        else if (Days is not null)
        {
            var validIds = Items.Where(i => i.Category != "unknown").Select(i => i.ItemId).ToHashSet(StringComparer.Ordinal);
            if (Days.Any(d => d?.AnchorItemIds is { Length: > 0 } anchors && anchors.Any(id => !validIds.Contains(id))))
                yield return new("Món ghim không tồn tại trong tủ hoặc chưa rõ nhóm đồ.", [nameof(Days)]);
        }
    }
}

public sealed class WeeklySwapDayRequest : IValidatableObject
{
    [Required]
    public WeeklyDayInput TargetDay { get; init; } = null!;

    public WeeklyLocation? Location { get; init; }

    [RegularExpression("^(auto|minimalist|smart_casual|korean_soft|streetwear|old_money)$")]
    public string? StylePreset { get; init; }

    public StyleMemory? StyleMemory { get; init; }

    [Required, MinLength(1), MaxLength(200)]
    public List<OutfitItem> Items { get; init; } = [];

    [Required, MinLength(1), MaxLength(6)]
    public string[] CurrentItemIds { get; init; } = [];

    [MaxLength(10)]
    public List<string[]> ExcludedOutfits { get; init; } = [];

    [MaxLength(6)]
    public string[]? PreviousDayItemIds { get; init; }

    [MaxLength(6)]
    public string[]? NextDayItemIds { get; init; }

    public IEnumerable<ValidationResult> Validate(ValidationContext context)
    {
        if (Items is not null)
        {
            if (Items.Any(item => item is null))
                yield return new("Danh sách chứa món rỗng.", [nameof(Items)]);
            else if (Items.Select(item => item.ItemId).Distinct(StringComparer.Ordinal).Count() != Items.Count)
                yield return new("Mã món phải khác nhau.", [nameof(Items)]);
            else if (TargetDay?.AnchorItemIds is { Length: > 0 } anchors)
            {
                var validIds = Items.Where(i => i.Category != "unknown").Select(i => i.ItemId).ToHashSet(StringComparer.Ordinal);
                if (anchors.Any(id => !validIds.Contains(id)))
                    yield return new("Món ghim không tồn tại trong tủ hoặc chưa rõ nhóm đồ.", [nameof(TargetDay)]);
            }
        }

        if (CurrentItemIds is not null && !ValidIds(CurrentItemIds, 1, 6))
            yield return new("Bộ hiện tại cần 1–6 mã món hợp lệ, không lặp.", [nameof(CurrentItemIds)]);

        if (ExcludedOutfits is not null && ExcludedOutfits.Any(ids => ids is null || !ValidIds(ids, 1, 6)))
            yield return new("Mỗi bộ loại trừ cần 1–6 mã món hợp lệ, không lặp.", [nameof(ExcludedOutfits)]);

        if (PreviousDayItemIds is { Length: > 0 } && !ValidIds(PreviousDayItemIds, 1, 6))
            yield return new("Danh sách món ngày trước không hợp lệ.", [nameof(PreviousDayItemIds)]);

        if (NextDayItemIds is { Length: > 0 } && !ValidIds(NextDayItemIds, 1, 6))
            yield return new("Danh sách món ngày sau không hợp lệ.", [nameof(NextDayItemIds)]);
    }

    private static bool ValidIds(string[] ids, int min, int max) =>
        ids.Length >= min && ids.Length <= max &&
        ids.All(id => !string.IsNullOrWhiteSpace(id) && id.Length <= 128) &&
        ids.Distinct(StringComparer.Ordinal).Count() == ids.Length;
}

public sealed record DailyWeatherSummary(
    DateOnly Date,
    double TempMinC,
    double TempMaxC,
    int? PrecipitationProbability,
    string ConditionCode,
    string ConditionVi,
    [property: JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)] double? ApparentTempMinC = null,
    [property: JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)] double? ApparentTempMaxC = null,
    [property: JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)] double? WindSpeedMaxKmh = null,
    [property: JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)] double? UvIndexMax = null);

public sealed record WeeklyDayOutfit(
    DateOnly Date,
    string Occasion,
    string[] ItemIds,
    string Explanation,
    string[] StyleBadges,
    DailyWeatherSummary? Weather,
    bool HasAdjacentRepeat = false);

public sealed record WeeklyOutfitResponse(
    WeeklyDayOutfit[] Days,
    string Status = "ok",
    string? Notice = null,
    string[]? Understood = null,
    MissingItemAlert[]? MissingItems = null);

public sealed record WeeklySwapDayResponse(
    WeeklyDayOutfit? Day,
    string Status = "ok",
    string? Notice = null,
    string[]? Understood = null,
    MissingItemAlert[]? MissingItems = null);

public sealed record WeatherLookupResult(
    IReadOnlyDictionary<DateOnly, DailyWeatherSummary> ByDate,
    bool Unavailable);
