using System.Text.Json;
using ClosetMind.Application.Abstractions;
using ClosetMind.Application.Exceptions;
using ClosetMind.Application.Models;

namespace ClosetMind.Application.Services;

public sealed class OutfitSuggestionService(
    ILlmChatOrchestrator llm,
    OutfitPreferenceService preferences,
    FashionPlaybookStore playbook,
    IWeatherProvider weather,
    TimeProvider time)
{
    private static readonly JsonSerializerOptions Json = new(JsonSerializerDefaults.Web);
    private sealed record OutfitCandidate(string[]? ItemIds, string? Explanation);

    public async Task<OutfitSuggestionResponse> SuggestAsync(OutfitSuggestionRequest request, CancellationToken ct, string? uid = null)
    {
        ct.ThrowIfCancellationRequested();
        if (request.ExcludedOutfits.Count == 30)
            return new([], "session_limit_reached");
        var maxOutfits = Math.Min(3, 30 - request.ExcludedOutfits.Count);
        var confirmed = preferences.ReadConfirmed(request, uid);
        var genderIntent = WardrobeContextBuilder.ResolveGenderIntent(request.Preferences, request.StyleMemory?.GenderPreference);

        var items = request.Items
            .Where(item => item.Category != "unknown" &&
                           OutfitPreferenceService.Eligible(item, confirmed.Rules) &&
                           WeeklyOutfitGuardrails.IsCompatibleWithGender(item, genderIntent))
            .ToArray();

        var missing = request.Items.Count(item => item.Category != "unknown" && confirmed.Rules.Any(rule =>
            OutfitPreferenceService.Applies(rule, item) && !OutfitPreferenceService.Known(rule, item)));
        var notice = missing == 0 ? null : $"Đã bỏ qua {missing} món vì thiếu thông tin để kiểm điều kiện.";

        OutfitSuggestionResponse NoMatch() => new([], "no_matching_outfits",
            "Chưa có bộ đáp ứng điều kiện đã xác nhận." + (notice is null ? "" : " " + notice));

        if (confirmed.Rules.Length > 0 && (!OutfitValidation.CanMakeOutfit(items) || confirmed.Rules.Any(rule =>
            rule.Mode == "require" && !items.Any(item => OutfitPreferenceService.Matches(rule, item)))))
            return NoMatch();

        if (!OutfitValidation.CanMakeOutfit(items))
        {
            var msg = genderIntent switch
            {
                GenderIntent.Men => "Tủ hiện chưa đủ món đồ nam phù hợp (cần ít nhất Áo + Quần).",
                GenderIntent.Women => "Tủ hiện chưa đủ món đồ nữ phù hợp (cần Áo + Quần/Chân váy hoặc Váy liền + Giày).",
                _ => "Tủ chưa đủ nhóm: cần Áo + Quần/Chân váy hoặc Váy liền + Giày."
            };
            throw new AiProviderException(422, msg);
        }

        if (!OutfitValidation.CanSatisfyAnchors(items, request.AnchorItemIds, out var anchorError))
            throw new AiProviderException(422, anchorError!);

        var today = DateOnly.FromDateTime(time.GetUtcNow().UtcDateTime);
        DailyWeatherSummary? todayWeather = null;
        if (request.Location is not null)
        {
            var weatherResult = await weather.GetDailyForecastAsync(request.Location, ct);
            weatherResult.ByDate.TryGetValue(today, out todayWeather);
        }

        var guidance = playbook.BuildPromptGuidance(request.StylePreset);
        var styleMemory = OutfitValidation.FilterStyleMemory(request.StyleMemory, items);
        var weatherMode = todayWeather is not null ? "live_forecast" : "none";

        var userContent = JsonSerializer.Serialize(new
        {
            request.Occasion,
            occasionLabelVi = WardrobeContextBuilder.OccasionLabelVi(request.Occasion),
            genderConstraint = WeeklyOutfitGuardrails.GenderConstraintLabel(genderIntent),
            anchorItemIds = request.AnchorItemIds is { Length: > 0 } ? request.AnchorItemIds : null,
            seasonContext = WardrobeContextBuilder.BuildSeasonContext(today, null, today, weatherMode),
            weather = WardrobeContextBuilder.BuildWeatherPromptObject(todayWeather),
            stylePreset = guidance.StylePreset,
            fashionPlaybook = new
            {
                coreRules = guidance.CoreRules,
                selectedPreset = new { guidance.LabelVi, guidance.Summary }
            },
            preferences = confirmed.SoftPreferences,
            mandatoryRules = confirmed.Rules,
            styleMemory,
            wardrobeSummary = WardrobeContextBuilder.BuildWardrobeSummary(items, today),
            items = items.Select(i => WardrobeContextBuilder.ToEnrichedPromptItem(i, today)).ToArray(),
            request.ExcludedOutfits,
            maxOutfits
        }, Json);

        if (userContent.Length > 65_536)
            throw new AiProviderException(400, "Dữ liệu tủ đồ gửi lên quá dài. Vui lòng rút gọn ghi chú hoặc mô tả món đồ.");

        var schema = StylistPromptBuilder.BuildQuickSuggestSchema(items);
        var effort = confirmed.Rules.Length > 0 || request.AnchorItemIds is { Length: > 0 } ||
                     todayWeather is not null || items.Length >= 25
            ? LlmReasoningEffort.Medium
            : LlmReasoningEffort.Low;

        var content = await llm.CompleteJsonAsync(
            new LlmJsonRequest(
                "outfit_suggestions",
                StylistPromptBuilder.QuickSuggestSystemPrompt,
                userContent,
                schema,
                MaxOutputTokens: 3072,
                ReasoningEffort: effort,
                TaskRole: LlmTaskRole.Primary),
            ct);

        try
        {
            using var result = JsonDocument.Parse(content);
            var suggestions = result.RootElement.GetProperty("outfits");
            if (suggestions.ValueKind != JsonValueKind.Array)
                throw new JsonException();

            var outfits = new List<OutfitSuggestion>();
            var mainSelections = request.ExcludedOutfits.Select(ids => ids.ToHashSet(StringComparer.Ordinal)).ToList();
            var hasValidOutfit = false;
            var violatesRules = false;
            var allItemMap = request.Items.ToDictionary(item => item.ItemId, StringComparer.Ordinal);
            var eligibleIds = items.Select(item => item.ItemId).ToHashSet(StringComparer.Ordinal);

            foreach (var suggestion in suggestions.EnumerateArray())
            {
                OutfitCandidate? outfit;
                try { outfit = suggestion.Deserialize<OutfitCandidate>(Json); }
                catch (JsonException) { continue; }
                if (outfit is null || outfit.ItemIds is null || outfit.ItemIds.Length is < 2 or > 6 ||
                    string.IsNullOrWhiteSpace(outfit.Explanation) || outfit.Explanation.Length > 1000 ||
                    outfit.ItemIds.Any(string.IsNullOrWhiteSpace) ||
                    outfit.ItemIds.Distinct(StringComparer.Ordinal).Count() != outfit.ItemIds.Length ||
                    !OutfitValidation.TryReadStyleBadges(suggestion, out var styleBadges))
                    continue;

                var selected = outfit.ItemIds.Select(id => allItemMap.GetValueOrDefault(id)).ToArray();
                if (selected.Any(item => item is null || item.Category == "unknown") ||
                    !OutfitValidation.IsValidSelection(selected) ||
                    !OutfitValidation.ContainsAllAnchors(outfit.ItemIds, request.AnchorItemIds))
                    continue;

                hasValidOutfit = true;
                var nonNullSelected = selected.Select(item => item!).ToArray();
                if (nonNullSelected.Any(item => !eligibleIds.Contains(item.ItemId)) ||
                    !OutfitPreferenceService.Satisfies(nonNullSelected, confirmed.Rules))
                {
                    violatesRules = true;
                    continue;
                }

                // So tập món chính, không phụ thuộc thứ tự hoặc áo khoác/phụ kiện.
                var mainItems = nonNullSelected
                    .Where(item => item.Category is "top" or "pants" or "skirt" or "dress" or "shoes")
                    .Select(item => item.ItemId)
                    .ToHashSet(StringComparer.Ordinal);
                if (mainSelections.Any(previous => previous.SetEquals(mainItems))) continue;

                mainSelections.Add(mainItems);
                var safeExplanation = WeeklyOutfitGuardrails.EnsureGroundedExplanation(
                    outfit.Explanation.Trim(),
                    nonNullSelected,
                    request.Occasion,
                    guidance,
                    todayWeather);
                var safeBadges = WeeklyOutfitGuardrails.FilterGroundedStyleBadges(
                    styleBadges,
                    nonNullSelected,
                    todayWeather);

                outfits.Add(new(outfit.ItemIds, safeExplanation, safeBadges));
                if (outfits.Count == maxOutfits) break;
            }

            if (outfits.Count == 0 && confirmed.Rules.Length > 0 && (violatesRules || suggestions.GetArrayLength() == 0))
                return NoMatch();
            if (outfits.Count == 0 && (request.ExcludedOutfits.Count == 0 ||
                !hasValidOutfit && suggestions.GetArrayLength() > 0))
                throw new JsonException();

            ct.ThrowIfCancellationRequested();
            return new(outfits.ToArray(), outfits.Count == 0 ? "no_new_outfits" : "ok", notice);
        }
        catch (Exception error) when (error is JsonException or KeyNotFoundException or InvalidOperationException or IndexOutOfRangeException or ArgumentException)
        {
            throw new AiProviderException(502, "AI trả bộ phối không hợp lệ. Chưa có bộ nào được lưu; bạn có thể thử lại.");
        }
    }
}
