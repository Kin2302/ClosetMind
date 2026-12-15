using System.ComponentModel.DataAnnotations;
using System.Text.Json.Serialization;

namespace ClosetMind.Application.Models;

public sealed class TravelPackRequest : IValidatableObject
{
    [Required, StringLength(120, MinimumLength = 2)]
    public string Destination { get; init; } = "";

    public WeeklyLocation? Location { get; init; }

    [Required, MinLength(3), MaxLength(7)]
    public List<WeeklyDayInput> Days { get; init; } = [];

    [MaxLength(5)]
    public string[]? Concepts { get; init; }

    [StringLength(240)]
    public string? UserNeeds { get; init; }

    [RegularExpression("^(auto|minimalist|smart_casual|korean_soft|streetwear|old_money)$")]
    public string? StylePreset { get; init; }

    [RegularExpression("^(minimal|balanced|variety)$")]
    public string? PackingMode { get; init; }

    public StyleMemory? StyleMemory { get; init; }

    [Required, MinLength(1), MaxLength(200)]
    public List<OutfitItem> Items { get; init; } = [];

    public IEnumerable<ValidationResult> Validate(ValidationContext context)
    {
        if (string.IsNullOrWhiteSpace(Destination) || Destination.Trim().Length < 2)
            yield return new("Tên địa danh cần tối thiểu 2 ký tự.", [nameof(Destination)]);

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
                    yield return new("Khoảng thời gian chuyến đi không vượt quá 14 ngày.", [nameof(Days)]);
            }
        }

        if (Concepts is not null)
        {
            foreach (var c in Concepts)
            {
                if (string.IsNullOrWhiteSpace(c) || c.Trim().Length > 40)
                {
                    yield return new("Mỗi concept phải từ 1–40 ký tự.", [nameof(Concepts)]);
                    break;
                }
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

public sealed class TravelSwapDayRequest : IValidatableObject
{
    [Required, StringLength(120, MinimumLength = 2)]
    public string Destination { get; init; } = "";

    [Required]
    public WeeklyDayInput TargetDay { get; init; } = null!;

    public WeeklyLocation? Location { get; init; }

    [MaxLength(5)]
    public string[]? Concepts { get; init; }

    [StringLength(240)]
    public string? UserNeeds { get; init; }

    [StringLength(400)]
    public string? DestinationSummary { get; init; }

    [RegularExpression("^(auto|minimalist|smart_casual|korean_soft|streetwear|old_money)$")]
    public string? StylePreset { get; init; }

    [RegularExpression("^(minimal|balanced|variety)$")]
    public string? PackingMode { get; init; }

    public StyleMemory? StyleMemory { get; init; }

    [Required, MinLength(1), MaxLength(200)]
    public List<OutfitItem> Items { get; init; } = [];

    [Required, MinLength(1), MaxLength(6)]
    public string[] CurrentItemIds { get; init; } = [];

    [MaxLength(30)]
    public string[]? PreferredPackedItemIds { get; init; }

    [MaxLength(10)]
    public List<string[]> ExcludedOutfits { get; init; } = [];

    [MaxLength(6)]
    public string[]? PreviousDayItemIds { get; init; }

    [MaxLength(6)]
    public string[]? NextDayItemIds { get; init; }

    public IEnumerable<ValidationResult> Validate(ValidationContext context)
    {
        if (string.IsNullOrWhiteSpace(Destination) || Destination.Trim().Length < 2)
            yield return new("Tên địa danh cần tối thiểu 2 ký tự.", [nameof(Destination)]);

        if (Concepts is not null)
        {
            foreach (var c in Concepts)
            {
                if (string.IsNullOrWhiteSpace(c) || c.Trim().Length > 40)
                {
                    yield return new("Mỗi concept phải từ 1–40 ký tự.", [nameof(Concepts)]);
                    break;
                }
            }
        }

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

        if (PreferredPackedItemIds is { Length: > 0 } && !ValidIds(PreferredPackedItemIds, 1, 30))
            yield return new("Danh sách món đang có sẵn trong vali không hợp lệ.", [nameof(PreferredPackedItemIds)]);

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

public sealed record DestinationSource(string Title, string Url);

public sealed record DestinationTravelProfile(
    string ClimateNuance,
    string TerrainAndFootwear,
    string? CulturalDressCode,
    string[] PhotoPalette,
    string[] EssentialHints);

public sealed record DestinationInsight(
    string Query,
    string ResolvedName,
    string? Country,
    WeeklyLocation? Coordinates,
    string VibeSummary,
    string? DressEtiquette,
    string[] SuggestedConcepts,
    bool UsedLiveSearch,
    DestinationSource[] Sources,
    [property: JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)] DestinationTravelProfile? TravelProfile = null);

public sealed record PackingItemUsage(string ItemId, int WearDaysCount);

public sealed record PackingSummary(
    string[] PackedItemIds,
    int UniqueItemCount,
    int TotalOutfitSlots,
    int SavedItemCount,
    PackingItemUsage[] ItemUsages,
    string[] PackingTips);

public sealed record AgentStepTrace(
    string ToolName,
    string TitleVi,
    string SummaryVi,
    string Status,
    int LatencyMs);

public sealed record TravelPackResponse(
    DestinationInsight Destination,
    WeeklyDayOutfit[] Days,
    PackingSummary PackingSummary,
    AgentStepTrace[] AgentSteps,
    string Status = "ok",
    string? Notice = null,
    string[]? Understood = null,
    MissingItemAlert[]? MissingItems = null);

public sealed record TravelSwapDayResponse(
    WeeklyDayOutfit? Day,
    AgentStepTrace[] AgentSteps,
    string Status = "ok",
    string? Notice = null,
    string[]? Understood = null,
    MissingItemAlert[]? MissingItems = null);
