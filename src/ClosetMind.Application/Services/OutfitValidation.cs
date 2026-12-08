using System.Text.Json;
using ClosetMind.Application.Models;

namespace ClosetMind.Application.Services;

public static class OutfitValidation
{
    public static bool CanMakeOutfit(IEnumerable<OutfitItem> items)
    {
        var categories = items.Select(item => item.Category).ToHashSet();
        return categories.Contains("top") && (categories.Contains("pants") || categories.Contains("skirt")) ||
            categories.Contains("dress") && categories.Contains("shoes");
    }

    public static bool IsValidSelection(OutfitItem?[] items)
    {
        int Count(string category) => items.Count(item => item!.Category == category);
        var separates = Count("top") == 1 && Count("pants") + Count("skirt") == 1 && Count("dress") == 0;
        var dress = Count("dress") == 1 && Count("top") + Count("pants") + Count("skirt") == 0;
        return (separates && Count("shoes") <= 1 || dress && Count("shoes") == 1) &&
            Count("outerwear") <= 1 && Count("accessory") <= 2;
    }

    public static bool TryReadStyleBadges(JsonElement suggestion, out string[] badges)
    {
        badges = [];
        if (suggestion.ValueKind != JsonValueKind.Object) return false;
        if (!suggestion.TryGetProperty("styleBadges", out var prop)) return true;
        if (prop.ValueKind != JsonValueKind.Array) return false;

        var list = new List<string>();
        foreach (var entry in prop.EnumerateArray())
        {
            if (entry.ValueKind != JsonValueKind.String) return false;
            var text = entry.GetString()!.Trim().Normalize();
            if (text.Length == 0 || text.EnumerateRunes().Count() > 40) return false;
            if (list.Contains(text, StringComparer.OrdinalIgnoreCase)) continue;
            list.Add(text);
            if (list.Count > 3) return false;
        }
        badges = list.ToArray();
        return true;
    }

    public static bool CanSatisfyAnchors(OutfitItem[] eligibleItems, string[]? anchorIds, out string? errorMessage)
    {
        errorMessage = null;
        if (anchorIds is null || anchorIds.Length == 0)
            return true;

        var byId = eligibleItems.ToDictionary(i => i.ItemId, StringComparer.Ordinal);
        var anchors = new List<OutfitItem>(anchorIds.Length);
        foreach (var id in anchorIds)
        {
            if (!byId.TryGetValue(id, out var found))
            {
                errorMessage = "Món ghim không phù hợp với điều kiện lọc hoặc giới tính đã chọn.";
                return false;
            }
            anchors.Add(found);
        }

        int CountAnchor(string cat) => anchors.Count(i => i.Category == cat);
        if (CountAnchor("top") > 1 || CountAnchor("pants") + CountAnchor("skirt") > 1 ||
            CountAnchor("dress") > 1 || CountAnchor("shoes") > 1 ||
            CountAnchor("outerwear") > 1 || CountAnchor("accessory") > 2 ||
            (CountAnchor("dress") > 0 && CountAnchor("top") + CountAnchor("pants") + CountAnchor("skirt") > 0))
        {
            errorMessage = "Các món đang ghim bị trùng nhóm đồ hoặc xung đột (ví dụ váy liền không đi cùng áo/quần rời).";
            return false;
        }

        var hasDressAnchor = CountAnchor("dress") == 1;
        var hasTopOrBottomAnchor = CountAnchor("top") > 0 || CountAnchor("pants") > 0 || CountAnchor("skirt") > 0;
        var cats = eligibleItems.Select(i => i.Category).ToHashSet(StringComparer.Ordinal);

        if (hasDressAnchor && !cats.Contains("shoes"))
        {
            errorMessage = "Khi ghim váy liền, tủ cần có ít nhất 1 đôi giày phù hợp để hoàn thiện bộ.";
            return false;
        }

        if (hasTopOrBottomAnchor)
        {
            var canTop = CountAnchor("top") == 1 || cats.Contains("top");
            var canBottom = CountAnchor("pants") + CountAnchor("skirt") == 1 || cats.Contains("pants") || cats.Contains("skirt");
            if (!canTop || !canBottom)
            {
                errorMessage = "Tủ chưa đủ món còn lại (áo hoặc quần/chân váy) để phối cùng món đang ghim.";
                return false;
            }
        }

        return true;
    }

    public static bool ContainsAllAnchors(string[] itemIds, string[]? anchorIds)
    {
        if (anchorIds is null || anchorIds.Length == 0)
            return true;
        var set = itemIds.ToHashSet(StringComparer.Ordinal);
        return anchorIds.All(set.Contains);
    }

    public static object? FilterStyleMemory(StyleMemory? memory, OutfitItem[] items)
    {
        if (memory is null) return null;
        var validIds = items.Select(item => item.ItemId).ToHashSet(StringComparer.Ordinal);
        var likedOutfits = (memory.LikedOutfits ?? [])
            .Select(ids => ids.Where(validIds.Contains).Distinct(StringComparer.Ordinal).ToArray())
            .Where(ids => ids.Length >= 2)
            .ToArray();
        var preferredStyleTags = (memory.PreferredStyleTags ?? [])
            .Select(tag => tag.Trim())
            .Where(tag => tag.Length > 0)
            .Distinct(StringComparer.OrdinalIgnoreCase)
            .ToArray();
        var preferredColors = (memory.PreferredColors ?? [])
            .Where(color => color != "other")
            .Distinct(StringComparer.Ordinal)
            .ToArray();
        var avoidedItemIds = (memory.AvoidedItemIds ?? [])
            .Where(validIds.Contains)
            .Distinct(StringComparer.Ordinal)
            .ToArray();
        var genderPreference = string.IsNullOrWhiteSpace(memory.GenderPreference) || memory.GenderPreference == "any"
            ? null
            : memory.GenderPreference;

        if (likedOutfits.Length == 0 && preferredStyleTags.Length == 0 &&
            preferredColors.Length == 0 && avoidedItemIds.Length == 0 && genderPreference is null)
            return null;

        return new { likedOutfits, preferredStyleTags, preferredColors, avoidedItemIds, genderPreference };
    }
}
