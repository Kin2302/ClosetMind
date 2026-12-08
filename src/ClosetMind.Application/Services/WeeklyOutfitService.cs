using System.Globalization;
using System.Text.Json;
using ClosetMind.Application.Abstractions;
using ClosetMind.Application.Exceptions;
using ClosetMind.Application.Models;
using ClosetMind.Application.Options;
using Microsoft.Extensions.Options;

namespace ClosetMind.Application.Services;

public sealed class WeeklyOutfitService(
    ILlmChatOrchestrator llm,
    FashionPlaybookStore playbook,
    IWeatherProvider weather,
    TimeProvider time,
    IOptions<LlmOptions> llmOptions)
{
    private static readonly JsonSerializerOptions Json = new(JsonSerializerDefaults.Web);

    private sealed record WeeklyDayCandidate(string? Date, string[]? ItemIds, string? Explanation);
    private sealed record SwapCandidate(string[]? ItemIds, string? Explanation);
    private sealed record ValidCandidate(string[] ItemIds, OutfitItem[] Items, string Explanation, string[] StyleBadges);

    public async Task<WeeklyOutfitResponse> GenerateAsync(WeeklyOutfitRequest request, CancellationToken ct)
    {
        ct.ThrowIfCancellationRequested();
        var items = request.Items.Where(item => item.Category != "unknown").ToArray();
        if (!OutfitValidation.CanMakeOutfit(items))
            throw new AiProviderException(422, "Tủ chưa đủ nhóm: cần Áo + Quần/Chân váy hoặc Váy liền + Giày.");

        var intentByDate = new Dictionary<DateOnly, GenderIntent>();
        var eligibleByDate = new Dictionary<DateOnly, OutfitItem[]>();
        var anchorsByDate = new Dictionary<DateOnly, string[]?>();
        foreach (var day in request.Days)
        {
            var intent = WardrobeContextBuilder.ResolveGenderIntent(day.Note, request.StyleMemory?.GenderPreference);
            var eligible = WeeklyOutfitGuardrails.FilterEligibleItems(items, intent);
            if (!OutfitValidation.CanMakeOutfit(eligible))
            {
                var msg = intent switch
                {
                    GenderIntent.Men => "Tủ hiện chưa đủ món đồ nam phù hợp (cần ít nhất Áo + Quần).",
                    GenderIntent.Women => "Tủ hiện chưa đủ món đồ nữ phù hợp (cần Áo + Quần/Chân váy hoặc Váy liền + Giày).",
                    _ => "Tủ chưa đủ nhóm: cần Áo + Quần/Chân váy hoặc Váy liền + Giày."
                };
                throw new AiProviderException(422, msg);
            }
            if (!OutfitValidation.CanSatisfyAnchors(eligible, day.AnchorItemIds, out var anchorErr))
                throw new AiProviderException(422, anchorErr!);

            intentByDate[day.Date] = intent;
            eligibleByDate[day.Date] = eligible;
            anchorsByDate[day.Date] = day.AnchorItemIds;
        }

        var promptItems = eligibleByDate.Values
            .SelectMany(list => list)
            .DistinctBy(item => item.ItemId, StringComparer.Ordinal)
            .ToArray();

        var weatherResult = await weather.GetDailyForecastAsync(request.Location, ct);
        var guidance = playbook.BuildPromptGuidance(request.StylePreset);
        var styleMemory = OutfitValidation.FilterStyleMemory(request.StyleMemory, promptItems);
        var eligibleMapByDate = eligibleByDate.ToDictionary(
            kv => kv.Key,
            kv => kv.Value.ToDictionary(item => item.ItemId, StringComparer.Ordinal));
        var today = DateOnly.FromDateTime(time.GetUtcNow().UtcDateTime);

        var daySpecs = request.Days.Select(day =>
        {
            weatherResult.ByDate.TryGetValue(day.Date, out var dailyWeather);
            return new
            {
                date = FormatDate(day.Date),
                day.Occasion,
                occasionLabelVi = WardrobeContextBuilder.OccasionLabelVi(day.Occasion),
                note = string.IsNullOrWhiteSpace(day.Note) ? null : day.Note.Trim(),
                anchorItemIds = day.AnchorItemIds is { Length: > 0 } ? day.AnchorItemIds : null,
                genderConstraint = WeeklyOutfitGuardrails.GenderConstraintLabel(intentByDate[day.Date]),
                weather = WardrobeContextBuilder.BuildWeatherPromptObject(dailyWeather)
            };
        }).ToArray();

        var expectedDates = request.Days.Select(d => FormatDate(d.Date)).ToArray();
        var weatherMode = request.Location is null || weatherResult.Unavailable ? "none" : "live_forecast";

        var userContent = JsonSerializer.Serialize(new
        {
            stylePreset = guidance.StylePreset,
            seasonContext = WardrobeContextBuilder.BuildSeasonContext(request.Days[0].Date, request.Days[^1].Date, today, weatherMode),
            fashionPlaybook = new
            {
                coreRules = guidance.CoreRules,
                selectedPreset = new { guidance.LabelVi, guidance.Summary }
            },
            styleMemory,
            wardrobeSummary = WardrobeContextBuilder.BuildWardrobeSummary(promptItems, today),
            days = daySpecs,
            items = promptItems.Select(i => WardrobeContextBuilder.ToEnrichedPromptItem(i, today)).ToArray()
        }, Json);

        if (userContent.Length > 65_536)
            throw new AiProviderException(400, "Dữ liệu tủ đồ gửi lên quá dài. Vui lòng rút gọn ghi chú hoặc mô tả món đồ.");

        var schema = StylistPromptBuilder.BuildWeeklyDaysSchema(expectedDates, promptItems, isCritique: false);
        var content = await llm.CompleteJsonAsync(
            new LlmJsonRequest(
                "weekly_outfits",
                StylistPromptBuilder.WeeklyRound1SystemPrompt,
                userContent,
                schema,
                MaxOutputTokens: 4096,
                ReasoningEffort: LlmReasoningEffort.Medium,
                TaskRole: LlmTaskRole.Primary),
            ct);

        try
        {
            var parsedByDate = new Dictionary<DateOnly, ValidCandidate>();
            TryMergeValidDays(content, eligibleMapByDate, anchorsByDate, parsedByDate);

            var missingDays = request.Days.Where(d => !parsedByDate.ContainsKey(d.Date)).ToArray();
            if (missingDays.Length > 0)
            {
                var repairDates = missingDays.Select(FormatDate).ToArray();
                var repairDaySpecs = daySpecs.Where(spec => repairDates.Contains(spec.date, StringComparer.Ordinal)).ToArray();
                var repairItems = missingDays
                    .SelectMany(d => eligibleByDate[d.Date])
                    .DistinctBy(item => item.ItemId, StringComparer.Ordinal)
                    .ToArray();
                var repairStyleMemory = OutfitValidation.FilterStyleMemory(request.StyleMemory, repairItems);
                var alreadyPlannedPrimary = parsedByDate
                    .OrderBy(kv => kv.Key)
                    .ToDictionary(kv => FormatDate(kv.Key), kv => PrimaryRepeatIds(kv.Value.Items).ToArray());

                var repairUserContent = JsonSerializer.Serialize(new
                {
                    stylePreset = guidance.StylePreset,
                    fashionPlaybook = new
                    {
                        coreRules = guidance.CoreRules,
                        selectedPreset = new { guidance.LabelVi, guidance.Summary }
                    },
                    styleMemory = repairStyleMemory,
                    alreadyPlannedPrimaryItemIdsByDate = alreadyPlannedPrimary,
                    days = repairDaySpecs,
                    items = repairItems.Select(i => WardrobeContextBuilder.ToEnrichedPromptItem(i, today)).ToArray()
                }, Json);

                var repairSchema = StylistPromptBuilder.BuildWeeklyDaysSchema(repairDates, repairItems, isCritique: false);
                var repairContent = await llm.CompleteJsonAsync(
                    new LlmJsonRequest(
                        "weekly_outfits_repair",
                        StylistPromptBuilder.WeeklyRound1SystemPrompt,
                        repairUserContent,
                        repairSchema,
                        MaxOutputTokens: Math.Min(2560, 512 * missingDays.Length + 768),
                        ReasoningEffort: LlmReasoningEffort.Medium,
                        TaskRole: LlmTaskRole.Primary),
                    ct);
                TryMergeValidDays(repairContent, eligibleMapByDate, anchorsByDate, parsedByDate);
            }

            if (parsedByDate.Count != request.Days.Count || request.Days.Any(d => !parsedByDate.ContainsKey(d.Date)))
                throw new JsonException();

            if (llmOptions.Value.EnableSecondPassReview)
            {
                var refined = await TryCritiqueWeeklyAsync(
                    request,
                    parsedByDate,
                    daySpecs,
                    expectedDates,
                    promptItems,
                    eligibleMapByDate,
                    anchorsByDate,
                    guidance,
                    styleMemory,
                    today,
                    ct);
                if (refined is not null)
                    parsedByDate = refined;
            }

            var ordered = request.Days.Select(d =>
            {
                weatherResult.ByDate.TryGetValue(d.Date, out var dailyWeather);
                var candidate = parsedByDate[d.Date];
                var safeExplanation = WeeklyOutfitGuardrails.EnsureGroundedExplanation(
                    candidate.Explanation,
                    candidate.Items,
                    d.Occasion,
                    guidance,
                    dailyWeather);
                var safeBadges = WeeklyOutfitGuardrails.FilterGroundedStyleBadges(
                    candidate.StyleBadges,
                    candidate.Items,
                    dailyWeather);
                return (
                    Input: d,
                    Weather: dailyWeather,
                    Outfit: candidate with { Explanation = safeExplanation, StyleBadges = safeBadges });
            }).ToArray();

            MinimizeAdjacentRepeats(ordered);

            var finalDays = new WeeklyDayOutfit[ordered.Length];
            var anyRepeat = false;
            for (var i = 0; i < ordered.Length; i++)
            {
                var hasRepeat = i > 0 && HasPrimaryRepeat(ordered[i - 1].Outfit.Items, ordered[i].Outfit.Items);
                if (hasRepeat) anyRepeat = true;
                finalDays[i] = new(
                    ordered[i].Input.Date,
                    ordered[i].Input.Occasion,
                    ordered[i].Outfit.ItemIds,
                    ordered[i].Outfit.Explanation,
                    ordered[i].Outfit.StyleBadges,
                    ordered[i].Weather,
                    hasRepeat);
            }

            var notice = ComposeNotice(weatherResult.Unavailable, anyRepeat);
            return new(finalDays, "ok", notice);
        }
        catch (Exception error) when (error is JsonException or KeyNotFoundException or InvalidOperationException or IndexOutOfRangeException or ArgumentException)
        {
            throw new AiProviderException(502, "AI trả lịch phối đồ tuần không hợp lệ. Bạn có thể thử lại.");
        }
    }

    private async Task<Dictionary<DateOnly, ValidCandidate>?> TryCritiqueWeeklyAsync(
        WeeklyOutfitRequest request,
        Dictionary<DateOnly, ValidCandidate> draftByDate,
        object[] daySpecs,
        string[] expectedDates,
        OutfitItem[] promptItems,
        Dictionary<DateOnly, Dictionary<string, OutfitItem>> eligibleMapByDate,
        Dictionary<DateOnly, string[]?> anchorsByDate,
        PlaybookPromptGuidance guidance,
        object? styleMemory,
        DateOnly today,
        CancellationToken ct)
    {
        try
        {
            var draftPayload = request.Days.Select(d => new
            {
                date = FormatDate(d.Date),
                itemIds = draftByDate[d.Date].ItemIds,
                itemNames = draftByDate[d.Date].Items.Select(i => i.Name).ToArray(),
                explanation = draftByDate[d.Date].Explanation,
                styleBadges = draftByDate[d.Date].StyleBadges
            }).ToArray();

            var critiqueUserContent = JsonSerializer.Serialize(new
            {
                stylePreset = guidance.StylePreset,
                fashionPlaybook = new
                {
                    coreRules = guidance.CoreRules,
                    selectedPreset = new { guidance.LabelVi, guidance.Summary }
                },
                styleMemory,
                wardrobeSummary = WardrobeContextBuilder.BuildWardrobeSummary(promptItems, today),
                days = daySpecs,
                draftPlan = draftPayload,
                items = promptItems.Select(i => WardrobeContextBuilder.ToEnrichedPromptItem(i, today)).ToArray()
            }, Json);

            if (critiqueUserContent.Length > 65_536)
                return null;

            using var critiqueCts = CancellationTokenSource.CreateLinkedTokenSource(ct);
            critiqueCts.CancelAfter(TimeSpan.FromSeconds(25));

            var schema = StylistPromptBuilder.BuildWeeklyDaysSchema(expectedDates, promptItems, isCritique: true);
            var content = await llm.CompleteJsonAsync(
                new LlmJsonRequest(
                    "weekly_outfits_critique",
                    StylistPromptBuilder.WeeklyRound2CritiquePrompt,
                    critiqueUserContent,
                    schema,
                    MaxOutputTokens: 4096,
                    ReasoningEffort: LlmReasoningEffort.Low,
                    TaskRole: LlmTaskRole.Critique),
                critiqueCts.Token);

            var refined = new Dictionary<DateOnly, ValidCandidate>();
            TryMergeValidDays(content, eligibleMapByDate, anchorsByDate, refined);
            return refined.Count == request.Days.Count && request.Days.All(d => refined.ContainsKey(d.Date))
                ? refined
                : null;
        }
        catch (OperationCanceledException) when (ct.IsCancellationRequested)
        {
            throw;
        }
        catch
        {
            return null;
        }
    }

    public async Task<WeeklySwapDayResponse> SwapDayAsync(WeeklySwapDayRequest request, CancellationToken ct)
    {
        ct.ThrowIfCancellationRequested();
        var items = request.Items.Where(item => item.Category != "unknown").ToArray();
        if (!OutfitValidation.CanMakeOutfit(items))
            throw new AiProviderException(422, "Tủ chưa đủ nhóm: cần Áo + Quần/Chân váy hoặc Váy liền + Giày.");

        var targetIntent = WardrobeContextBuilder.ResolveGenderIntent(request.TargetDay.Note, request.StyleMemory?.GenderPreference);
        var eligibleItems = WeeklyOutfitGuardrails.FilterEligibleItems(items, targetIntent);
        if (!OutfitValidation.CanMakeOutfit(eligibleItems))
        {
            var msg = targetIntent switch
            {
                GenderIntent.Men => "Tủ hiện chưa đủ món đồ nam phù hợp (cần ít nhất Áo + Quần).",
                GenderIntent.Women => "Tủ hiện chưa đủ món đồ nữ phù hợp (cần Áo + Quần/Chân váy hoặc Váy liền + Giày).",
                _ => "Tủ chưa đủ nhóm: cần Áo + Quần/Chân váy hoặc Váy liền + Giày."
            };
            throw new AiProviderException(422, msg);
        }

        if (!OutfitValidation.CanSatisfyAnchors(eligibleItems, request.TargetDay.AnchorItemIds, out var anchorErr))
            throw new AiProviderException(422, anchorErr!);

        var weatherResult = await weather.GetDailyForecastAsync(request.Location, ct);
        weatherResult.ByDate.TryGetValue(request.TargetDay.Date, out var dayWeather);

        var guidance = playbook.BuildPromptGuidance(request.StylePreset);
        var styleMemory = OutfitValidation.FilterStyleMemory(request.StyleMemory, eligibleItems);
        var allItemMap = items.ToDictionary(item => item.ItemId, StringComparer.Ordinal);
        var eligibleItemMap = eligibleItems.ToDictionary(item => item.ItemId, StringComparer.Ordinal);
        var today = DateOnly.FromDateTime(time.GetUtcNow().UtcDateTime);

        var excludedMainSets = new List<HashSet<string>>();
        var excludedForPrompt = new List<string[]>();
        foreach (var rawIds in request.ExcludedOutfits.Prepend(request.CurrentItemIds))
        {
            var main = ExtractMainItemIds(rawIds, allItemMap);
            if (main.Count < 2 || excludedMainSets.Any(prev => prev.SetEquals(main))) continue;
            excludedMainSets.Add(main);
            excludedForPrompt.Add(main.ToArray());
        }

        var adjacentPrimaryIds = new HashSet<string>(StringComparer.Ordinal);
        foreach (var id in (request.PreviousDayItemIds ?? []).Concat(request.NextDayItemIds ?? []))
        {
            if (allItemMap.TryGetValue(id, out var item) && IsPrimaryRepeatCategory(item.Category))
                adjacentPrimaryIds.Add(id);
        }

        var userContent = JsonSerializer.Serialize(new
        {
            targetDay = new
            {
                date = FormatDate(request.TargetDay.Date),
                request.TargetDay.Occasion,
                occasionLabelVi = WardrobeContextBuilder.OccasionLabelVi(request.TargetDay.Occasion),
                note = string.IsNullOrWhiteSpace(request.TargetDay.Note) ? null : request.TargetDay.Note.Trim(),
                anchorItemIds = request.TargetDay.AnchorItemIds is { Length: > 0 } ? request.TargetDay.AnchorItemIds : null,
                genderConstraint = WeeklyOutfitGuardrails.GenderConstraintLabel(targetIntent),
                weather = WardrobeContextBuilder.BuildWeatherPromptObject(dayWeather)
            },
            stylePreset = guidance.StylePreset,
            fashionPlaybook = new
            {
                coreRules = guidance.CoreRules,
                selectedPreset = new { guidance.LabelVi, guidance.Summary }
            },
            styleMemory,
            excludedOutfits = excludedForPrompt,
            adjacentDayPrimaryItemIds = adjacentPrimaryIds.ToArray(),
            items = eligibleItems.Select(i => WardrobeContextBuilder.ToEnrichedPromptItem(i, today)).ToArray()
        }, Json);

        if (userContent.Length > 65_536)
            throw new AiProviderException(400, "Dữ liệu tủ đồ gửi lên quá dài. Vui lòng rút gọn ghi chú hoặc mô tả món đồ.");

        var schema = StylistPromptBuilder.BuildSwapCandidatesSchema(eligibleItems);
        var content = await llm.CompleteJsonAsync(
            new LlmJsonRequest(
                "weekly_swap_day",
                StylistPromptBuilder.WeeklySwapSystemPrompt,
                userContent,
                schema,
                MaxOutputTokens: 3072,
                ReasoningEffort: LlmReasoningEffort.Medium,
                TaskRole: LlmTaskRole.Primary),
            ct);

        try
        {
            using var result = JsonDocument.Parse(content);
            var rawCandidates = result.RootElement.GetProperty("candidates");
            if (rawCandidates.ValueKind != JsonValueKind.Array)
                throw new JsonException();

            var validNew = new List<ValidCandidate>();
            var seenMain = excludedMainSets.Select(set => new HashSet<string>(set, StringComparer.Ordinal)).ToList();
            var hasAnyStructurallyValid = false;

            foreach (var entry in rawCandidates.EnumerateArray())
            {
                SwapCandidate? candidate;
                try { candidate = entry.Deserialize<SwapCandidate>(Json); }
                catch (JsonException) { continue; }

                if (candidate is null ||
                    !TryValidateCandidate(candidate.ItemIds, candidate.Explanation, entry, eligibleItemMap, request.TargetDay.AnchorItemIds, out var valid))
                    continue;

                hasAnyStructurallyValid = true;
                var mainIds = valid.Items.Where(i => IsMainCategory(i.Category))
                    .Select(i => i.ItemId).ToHashSet(StringComparer.Ordinal);
                if (seenMain.Any(prev => prev.SetEquals(mainIds)))
                    continue;

                seenMain.Add(mainIds);
                validNew.Add(valid);
            }

            if (validNew.Count == 0)
            {
                if (!hasAnyStructurallyValid && rawCandidates.GetArrayLength() > 0)
                    throw new JsonException();
                return new(null, "no_new_outfits", ComposeNotice(weatherResult.Unavailable, hasRepeat: false));
            }

            var preferred = validNew.FirstOrDefault(c => !PrimaryRepeatIds(c.Items).Overlaps(adjacentPrimaryIds));
            var chosen = preferred ?? validNew[0];
            var hasRepeat = preferred is null;
            var safeExplanation = WeeklyOutfitGuardrails.EnsureGroundedExplanation(
                chosen.Explanation,
                chosen.Items,
                request.TargetDay.Occasion,
                guidance,
                dayWeather);
            var safeBadges = WeeklyOutfitGuardrails.FilterGroundedStyleBadges(
                chosen.StyleBadges,
                chosen.Items,
                dayWeather);

            var dayOutfit = new WeeklyDayOutfit(
                request.TargetDay.Date,
                request.TargetDay.Occasion,
                chosen.ItemIds,
                safeExplanation,
                safeBadges,
                dayWeather,
                hasRepeat);

            return new(dayOutfit, "ok", ComposeNotice(weatherResult.Unavailable, hasRepeat));
        }
        catch (Exception error) when (error is JsonException or KeyNotFoundException or InvalidOperationException or IndexOutOfRangeException or ArgumentException)
        {
            throw new AiProviderException(502, "AI trả phương án đổi ngày không hợp lệ. Bạn có thể thử lại.");
        }
    }

    private static bool TryValidateCandidate(
        string[]? itemIds,
        string? explanation,
        JsonElement entry,
        Dictionary<string, OutfitItem> itemMap,
        string[]? anchorIds,
        out ValidCandidate valid)
    {
        valid = null!;
        if (itemIds is null || itemIds.Length is < 2 or > 6 ||
            string.IsNullOrWhiteSpace(explanation) || explanation.Length > 1000 ||
            itemIds.Distinct(StringComparer.Ordinal).Count() != itemIds.Length ||
            !ReadClampedStyleBadges(entry, out var badges) ||
            !OutfitValidation.ContainsAllAnchors(itemIds, anchorIds))
            return false;

        var selected = new OutfitItem[itemIds.Length];
        for (var i = 0; i < itemIds.Length; i++)
        {
            if (itemIds[i] is null || !itemMap.TryGetValue(itemIds[i], out var found))
                return false;
            selected[i] = found;
        }
        if (!OutfitValidation.IsValidSelection(selected))
            return false;

        valid = new(itemIds, selected, explanation, badges);
        return true;
    }

    private static void TryMergeValidDays(
        string content,
        Dictionary<DateOnly, Dictionary<string, OutfitItem>> eligibleMapByDate,
        Dictionary<DateOnly, string[]?> anchorsByDate,
        Dictionary<DateOnly, ValidCandidate> parsedByDate)
    {
        using var result = JsonDocument.Parse(content);
        var rawDays = result.RootElement.GetProperty("days");
        if (rawDays.ValueKind != JsonValueKind.Array)
            throw new JsonException();

        foreach (var entry in rawDays.EnumerateArray())
        {
            WeeklyDayCandidate? candidate;
            try { candidate = entry.Deserialize<WeeklyDayCandidate>(Json); }
            catch (JsonException) { continue; }

            if (candidate is null ||
                !DateOnly.TryParseExact(candidate.Date, "yyyy-MM-dd", CultureInfo.InvariantCulture, DateTimeStyles.None, out var date) ||
                parsedByDate.ContainsKey(date) ||
                !eligibleMapByDate.TryGetValue(date, out var itemMap))
                continue;

            anchorsByDate.TryGetValue(date, out var anchors);
            if (!TryValidateCandidate(candidate.ItemIds, candidate.Explanation, entry, itemMap, anchors, out var valid))
                continue;

            parsedByDate[date] = valid;
        }
    }

    private static bool ReadClampedStyleBadges(JsonElement suggestion, out string[] badges)
    {
        badges = [];
        if (suggestion.ValueKind != JsonValueKind.Object) return false;
        if (!suggestion.TryGetProperty("styleBadges", out var prop)) return true;
        if (prop.ValueKind != JsonValueKind.Array) return false;

        var list = new List<string>(3);
        foreach (var entry in prop.EnumerateArray())
        {
            if (entry.ValueKind != JsonValueKind.String) return false;
            var text = entry.GetString()!.Trim().Normalize();
            if (text.Length == 0) continue;
            if (text.EnumerateRunes().Count() > 40)
            {
                text = string.Concat(text.EnumerateRunes().Take(40).Select(r => r.ToString())).TrimEnd();
                if (text.Length == 0) continue;
            }
            if (list.Contains(text, StringComparer.OrdinalIgnoreCase)) continue;
            list.Add(text);
            if (list.Count == 3) break;
        }
        badges = list.ToArray();
        return true;
    }

    private static string FormatDate(WeeklyDayInput day) => FormatDate(day.Date);

    private static void MinimizeAdjacentRepeats(
        (WeeklyDayInput Input, DailyWeatherSummary? Weather, ValidCandidate Outfit)[] days)
    {
        static int CountRepeats((WeeklyDayInput Input, DailyWeatherSummary? Weather, ValidCandidate Outfit)[] list)
        {
            var repeats = 0;
            for (var i = 1; i < list.Length; i++)
                if (HasPrimaryRepeat(list[i - 1].Outfit.Items, list[i].Outfit.Items))
                    repeats++;
            return repeats;
        }

        var current = CountRepeats(days);
        for (var round = 0; round < days.Length && current > 0; round++)
        {
            var improved = false;
            for (var a = 0; a < days.Length && !improved; a++)
            {
                for (var b = a + 1; b < days.Length; b++)
                {
                    if (!CanSafelySwapOutfits(days[a], days[b])) continue;
                    (days[a].Outfit, days[b].Outfit) = (days[b].Outfit, days[a].Outfit);
                    var next = CountRepeats(days);
                    if (next < current)
                    {
                        current = next;
                        improved = true;
                        break;
                    }
                    (days[a].Outfit, days[b].Outfit) = (days[b].Outfit, days[a].Outfit);
                }
            }
            if (!improved) break;
        }
    }

    private static bool CanSafelySwapOutfits(
        (WeeklyDayInput Input, DailyWeatherSummary? Weather, ValidCandidate Outfit) a,
        (WeeklyDayInput Input, DailyWeatherSummary? Weather, ValidCandidate Outfit) b)
    {
        if (a.Input.Occasion != b.Input.Occasion) return false;
        if (!string.Equals(a.Input.Note?.Trim() ?? "", b.Input.Note?.Trim() ?? "", StringComparison.OrdinalIgnoreCase))
            return false;
        var aAnchors = (a.Input.AnchorItemIds ?? []).ToHashSet(StringComparer.Ordinal);
        var bAnchors = (b.Input.AnchorItemIds ?? []).ToHashSet(StringComparer.Ordinal);
        if (!aAnchors.SetEquals(bAnchors))
            return false;
        if (WeeklyOutfitGuardrails.ContainsWeekdayOrDateReference(a.Outfit.Explanation) ||
            WeeklyOutfitGuardrails.ContainsWeekdayOrDateReference(b.Outfit.Explanation))
            return false;
        if (a.Weather is null && b.Weather is null) return true;
        if (a.Weather is null || b.Weather is null) return false;
        return a.Weather.ConditionCode == b.Weather.ConditionCode &&
               Math.Abs(a.Weather.TempMaxC - b.Weather.TempMaxC) <= 3.0 &&
               Math.Abs(a.Weather.TempMinC - b.Weather.TempMinC) <= 3.0;
    }

    private static bool HasPrimaryRepeat(OutfitItem[] a, OutfitItem[] b) =>
        PrimaryRepeatIds(a).Overlaps(PrimaryRepeatIds(b));

    private static HashSet<string> PrimaryRepeatIds(IEnumerable<OutfitItem> items) =>
        items.Where(item => IsPrimaryRepeatCategory(item.Category))
            .Select(item => item.ItemId)
            .ToHashSet(StringComparer.Ordinal);

    private static bool IsPrimaryRepeatCategory(string category) =>
        category is "top" or "pants" or "skirt" or "dress";

    private static bool IsMainCategory(string category) =>
        category is "top" or "pants" or "skirt" or "dress" or "shoes";

    private static HashSet<string> ExtractMainItemIds(string[] ids, Dictionary<string, OutfitItem> itemMap) =>
        ids.Where(id => itemMap.TryGetValue(id, out var item) && IsMainCategory(item.Category))
            .ToHashSet(StringComparer.Ordinal);

    private static string FormatDate(DateOnly date) => date.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture);

    private static string? ComposeNotice(bool weatherUnavailable, bool hasRepeat)
    {
        var parts = new List<string>(2);
        if (weatherUnavailable)
            parts.Add("Không lấy được dự báo thời tiết lúc này; lịch được phối theo dịp mặc và tủ đồ.");
        if (hasRepeat)
            parts.Add("Một số ngày liền kề dùng lại món chính vì tủ chưa đủ món thay thế.");
        return parts.Count == 0 ? null : string.Join(" ", parts);
    }
}
