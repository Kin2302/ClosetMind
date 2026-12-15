using System.Globalization;
using ClosetMind.Application.Models;

namespace ClosetMind.Application.Services;

/// <summary>
/// Pure helper methods for summarizing and building tips for travel capsule plans.
/// </summary>
internal static class TravelPackingAssembler
{
    private static readonly Dictionary<string, int> CategoryOrder = new(StringComparer.Ordinal)
    {
        ["outerwear"] = 0,
        ["top"] = 1,
        ["dress"] = 2,
        ["pants"] = 3,
        ["skirt"] = 4,
        ["shoes"] = 5,
        ["accessory"] = 6
    };

    public static PackingSummary BuildPackingSummary(
        WeeklyDayOutfit[] days,
        List<OutfitItem> allOrderedItems,
        DestinationInsight insight,
        string[] missingHints)
    {
        var itemMeta = new Dictionary<string, OutfitItem>(StringComparer.Ordinal);
        foreach (var item in allOrderedItems)
            itemMeta.TryAdd(item.ItemId, item);

        var wearCounts = new Dictionary<string, int>(StringComparer.Ordinal);
        var totalSlots = 0;
        foreach (var day in days)
        {
            totalSlots += day.ItemIds.Length;
            foreach (var id in day.ItemIds.Distinct(StringComparer.Ordinal))
                wearCounts[id] = wearCounts.GetValueOrDefault(id) + 1;
        }

        var orderedIds = wearCounts.Keys
            .OrderBy(id => CategoryOrder.GetValueOrDefault(itemMeta.GetValueOrDefault(id)?.Category ?? "", 99))
            .ThenByDescending(id => wearCounts[id])
            .ThenBy(id => id, StringComparer.Ordinal)
            .ToArray();

        var usages = wearCounts
            .OrderByDescending(kv => kv.Value)
            .ThenBy(kv => CategoryOrder.GetValueOrDefault(itemMeta.GetValueOrDefault(kv.Key)?.Category ?? "", 99))
            .ThenBy(kv => kv.Key, StringComparer.Ordinal)
            .Select(kv => new PackingItemUsage(kv.Key, kv.Value))
            .ToArray();

        var tips = BuildPackingTips(days, insight, missingHints);
        var uniqueCount = orderedIds.Length;
        var savedCount = Math.Max(0, totalSlots - uniqueCount);

        return new PackingSummary(
            PackedItemIds: orderedIds,
            UniqueItemCount: uniqueCount,
            TotalOutfitSlots: totalSlots,
            SavedItemCount: savedCount,
            ItemUsages: usages,
            PackingTips: tips);
    }

    public static string[] BuildPackingTips(WeeklyDayOutfit[] days, DestinationInsight insight, string[] missingHints)
    {
        var tips = new List<string>(5);
        var weathers = days.Select(d => d.Weather).Where(w => w is not null).Cast<DailyWeatherSummary>().ToArray();

        if (weathers.Length > 0)
        {
            if (weathers.Any(w => w.TempMinC <= 18.0))
                tips.Add("Nhiệt độ thấp nhất xuống dưới 18°C, nên mang theo áo khoác mỏng hoặc áo giữ nhiệt dễ phối lớp.");
            if (weathers.Any(w => w.TempMaxC >= 32.0 || (w.UvIndexMax ?? 0) >= 8.0))
                tips.Add("Ban ngày có lúc nắng gắt hoặc nhiệt độ cao, ưu tiên áo nhẹ và phụ kiện che nắng gọn.");
            if (weathers.Any(w => (w.PrecipitationProbability ?? 0) >= 50 ||
                w.ConditionCode.Contains("rain", StringComparison.OrdinalIgnoreCase) ||
                w.ConditionCode.Contains("storm", StringComparison.OrdinalIgnoreCase) ||
                w.ConditionCode.Contains("shower", StringComparison.OrdinalIgnoreCase) ||
                w.ConditionCode.Contains("drizzle", StringComparison.OrdinalIgnoreCase) ||
                w.ConditionCode.Contains("thunder", StringComparison.OrdinalIgnoreCase)))
                tips.Add("Dự báo có khả năng mưa hoặc dông, nên chuẩn bị thêm ô gấp gọn hoặc giày dễ vệ sinh.");
            if (weathers.Any(w => (w.WindSpeedMaxKmh ?? 0) >= 25.0))
                tips.Add("Có ngày gió khá mạnh, nên ưu tiên lớp khoác chắn gió gọn nhẹ.");
        }

        if (!string.IsNullOrWhiteSpace(insight.DressEtiquette))
            tips.Add(insight.DressEtiquette.Trim());

        foreach (var hint in missingHints)
        {
            if (tips.Count >= 5) break;
            if (!tips.Contains(hint, StringComparer.OrdinalIgnoreCase))
                tips.Add(hint);
        }

        return [.. tips.Take(5)];
    }

    public static HashSet<string> ExtractMainItemIds(string[] ids, Dictionary<string, OutfitItem> itemMap) =>
        ids.Where(id => itemMap.TryGetValue(id, out var item) && item.Category is "top" or "pants" or "skirt" or "dress" or "shoes")
            .ToHashSet(StringComparer.Ordinal);

    public static string FormatDate(DateOnly date) => date.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture);

    public static string? ComposeTravelNotice(bool seasonalMode, bool farFuture, PackingSummary summary)
    {
        if (farFuture)
            return $"Chuyến đi khởi hành sau hơn 14 ngày nên được phối theo khí hậu theo mùa; vali tối giản chỉ cần {summary.UniqueItemCount} món.";
        if (seasonalMode)
            return "Không lấy được dự báo thời tiết chi tiết lúc này; vali được xếp theo mùa đi, concept và nhu cầu chuyến đi.";
        if (summary.SavedItemCount > 0)
            return $"Vali tối giản chỉ cần {summary.UniqueItemCount} món cho {summary.TotalOutfitSlots} lượt phối đồ (giảm {summary.SavedItemCount} món trùng).";
        return null;
    }
}
