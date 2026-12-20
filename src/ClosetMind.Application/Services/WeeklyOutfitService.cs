using System.Globalization;
using ClosetMind.Application.Abstractions;
using ClosetMind.Application.Exceptions;
using ClosetMind.Application.Models;

namespace ClosetMind.Application.Services;

public sealed class WeeklyOutfitService(
    FashionStylistPipeline pipeline,
    IWeatherProvider weather)
{
    public async Task<WeeklyOutfitResponse> GenerateAsync(WeeklyOutfitRequest request, CancellationToken ct)
    {
        ct.ThrowIfCancellationRequested();
        var items = request.Items
            .Where(item => item.Category is not ("unknown" or "accessory"))
            .ToArray();
        if (!OutfitValidation.CanMakeOutfit(items))
            throw new AiProviderException(422, "Tủ chưa đủ nhóm: cần Áo + Quần/Chân váy hoặc Váy liền.");

        foreach (var day in request.Days)
        {
            if (!OutfitValidation.CanSatisfyAnchors(items, day.AnchorItemIds, out var anchorErr))
                throw new AiProviderException(422, anchorErr!);
        }

        var weatherResult = await weather.GetDailyForecastAsync(request.Location, ct);
        var daySpecs = request.Days.Select(day =>
        {
            weatherResult.ByDate.TryGetValue(day.Date, out var dailyWeather);
            return new IntentDaySpec(FormatDate(day.Date), day.Occasion, day.Note, dailyWeather);
        }).ToArray();

        var intent = await pipeline.ParseIntentAsync(
            new IntentParseInput(
                Mode: "weekly_no_repeat",
                StylePreset: request.StylePreset,
                GenderPreference: request.StyleMemory?.GenderPreference,
                PreferredColors: request.StyleMemory?.PreferredColors?.ToArray() ?? [],
                PreferredStyleTags: request.StyleMemory?.PreferredStyleTags?.ToArray() ?? [],
                Destination: null,
                Days: daySpecs),
            ct);

        var aiDays = request.Days.Select((day, idx) =>
        {
            var di = intent.Days[idx];
            return new FashionAiDayPlan(
                DayLabel: daySpecs[idx].DayLabel,
                Occasion: day.Occasion,
                Weather: FashionStylistPipeline.ToFashionWeather(daySpecs[idx].Weather),
                HardRules: di.HardRules,
                DressCodeColors: di.DressCodeColors,
                DressCodeName: di.DressCodeName,
                SoftPreferences: di.SoftPreferences,
                StyleQueryEn: di.StyleQueryEn,
                PinnedItemIds: day.AnchorItemIds ?? [],
                GenderPreference: di.GenderPreference,
                StylePreset: request.StylePreset,
                SlotQueriesEn: di.SlotQueriesEn);
        }).ToArray();

        var rec = await pipeline.RecommendAsync(
            aiDays,
            new FashionAiPlanningGoal("weekly_no_repeat", "minimal", [], CandidatePoolSize: 8),
            items,
            request.StyleMemory,
            ct);

        var weatherNotice = weatherResult.Unavailable
            ? "Không lấy được dự báo thời tiết lúc này; lịch được phối theo dịp mặc và tủ đồ."
            : null;
        var notice = FashionStylistPipeline.CombineNotices(
            weatherNotice,
            rec.SoftRelaxNote,
            [.. rec.ConflictNotes, .. (string.IsNullOrWhiteSpace(rec.Notice) ? Array.Empty<string>() : [rec.Notice])]);
        var missing = FashionStylistPipeline.MapMissingAlerts(rec.MissingItemsCIR);

        var itemById = items.ToDictionary(i => i.ItemId, StringComparer.Ordinal);
        var validResults = rec.Weekly
            .Where(w => w.Outfit is not null && w.Outfit.ItemIds.Length > 0)
            .OrderBy(w => w.DayIndex)
            .ToArray();

        if (validResults.Length != request.Days.Count)
            throw new AiProviderException(422, notice ?? "Tủ đồ hiện chưa đủ món phù hợp để lập lịch tuần.");

        var selectionDays = validResults.Select((w, idx) =>
        {
            var pool = w.Candidates is { Length: > 0 } ? w.Candidates : [w.Outfit!];
            var candInputs = pool.Select(c => new SelectionCandidateInput(
                c,
                FashionStylistPipeline.EnsureKnownItemIds(c.ItemIds, itemById))).ToArray();
            return new MultiDaySelectionDayInput(
                w.DayIndex,
                daySpecs[idx].DayLabel,
                request.Days[idx].Occasion,
                request.Days[idx].Note,
                daySpecs[idx].Weather,
                candInputs);
        }).ToArray();

        var selection = await pipeline.SelectMultiDayOutfitsAsync(
            new MultiDaySelectionRequest(
                Mode: "weekly_no_repeat",
                StylePreset: request.StylePreset,
                DestinationName: null,
                DestinationSummary: null,
                AlreadyPackedItemNames: null,
                AdjacentItemNames: null,
                Days: selectionDays),
            ct);

        notice = FashionStylistPipeline.CombineNotices(notice, selection.FallbackNotice, null);

        var finalDays = new WeeklyDayOutfit[request.Days.Count];
        var anyRepeat = false;
        for (var i = 0; i < request.Days.Count; i++)
        {
            var chosen = selection.Results[i];
            var chosenIds = chosen.ItemIds;
            var hasRepeat = i > 0 && HasPrimaryRepeat(
                finalDays[i - 1].ItemIds,
                chosenIds,
                itemById);
            if (hasRepeat) anyRepeat = true;

            finalDays[i] = new WeeklyDayOutfit(
                request.Days[i].Date,
                request.Days[i].Occasion,
                chosenIds,
                chosen.Explanation,
                chosen.StyleBadges,
                daySpecs[i].Weather,
                hasRepeat);
        }

        if (anyRepeat)
        {
            notice = FashionStylistPipeline.CombineNotices(
                notice,
                "Một số ngày liền kề dùng lại món chính vì tủ chưa đủ món thay thế.",
                null);
        }

        return new(finalDays, rec.Status, notice, intent.Understood, missing);
    }

    public async Task<WeeklySwapDayResponse> SwapDayAsync(WeeklySwapDayRequest request, CancellationToken ct)
    {
        ct.ThrowIfCancellationRequested();
        var items = request.Items
            .Where(item => item.Category is not ("unknown" or "accessory"))
            .ToArray();
        if (!OutfitValidation.CanMakeOutfit(items))
            throw new AiProviderException(422, "Tủ chưa đủ nhóm: cần Áo + Quần/Chân váy hoặc Váy liền.");

        if (!OutfitValidation.CanSatisfyAnchors(items, request.TargetDay.AnchorItemIds, out var anchorErr))
            throw new AiProviderException(422, anchorErr!);

        var weatherResult = await weather.GetDailyForecastAsync(request.Location, ct);
        weatherResult.ByDate.TryGetValue(request.TargetDay.Date, out var dayWeather);

        var targetLabel = FormatDate(request.TargetDay.Date);
        var intent = await pipeline.ParseIntentAsync(
            new IntentParseInput(
                Mode: "weekly_no_repeat",
                StylePreset: request.StylePreset,
                GenderPreference: request.StyleMemory?.GenderPreference,
                PreferredColors: request.StyleMemory?.PreferredColors?.ToArray() ?? [],
                PreferredStyleTags: request.StyleMemory?.PreferredStyleTags?.ToArray() ?? [],
                Destination: null,
                Days: [new IntentDaySpec(targetLabel, request.TargetDay.Occasion, request.TargetDay.Note, dayWeather)]),
            ct);

        var di = intent.Days[0];
        var (dayPlans, lockedDays, swapIdx) = BuildSwapContext(
            targetLabel,
            request.TargetDay.Occasion,
            dayWeather,
            di,
            request.TargetDay.AnchorItemIds,
            request.PreviousDayItemIds,
            request.NextDayItemIds);

        var excluded = request.ExcludedOutfits
            .Prepend(request.CurrentItemIds)
            .Where(ids => ids is { Length: > 0 })
            .ToList();

        var rec = await pipeline.RecommendAsync(
            dayPlans,
            new FashionAiPlanningGoal(
                Mode: "weekly_no_repeat",
                PackMode: "minimal",
                ExcludedOutfits: excluded,
                SwapDayIndex: swapIdx,
                LockedDays: lockedDays,
                CandidatePoolSize: 8),
            items,
            request.StyleMemory,
            ct);

        var targetDayResult = rec.Weekly.FirstOrDefault(w => w.DayIndex == swapIdx);
        var targetResult = targetDayResult?.Outfit;
        var weatherNotice = request.Location is not null && weatherResult.Unavailable
            ? "Không lấy được dự báo thời tiết lúc này; ngày này được phối theo dịp mặc và tủ đồ."
            : null;
        var notice = FashionStylistPipeline.CombineNotices(weatherNotice, rec.SoftRelaxNote, [.. rec.ConflictNotes, .. (string.IsNullOrWhiteSpace(rec.Notice) ? Array.Empty<string>() : [rec.Notice])]);
        var missing = FashionStylistPipeline.MapMissingAlerts(rec.MissingItemsCIR);

        if (rec.Status == "exhausted" || targetResult is null || targetResult.ItemIds.Length == 0)
            return new(null, "exhausted", notice, intent.Understood, missing);

        var itemById = items.ToDictionary(i => i.ItemId, StringComparer.Ordinal);
        var pool = targetDayResult!.Candidates is { Length: > 0 } ? targetDayResult.Candidates : [targetResult];
        var candInputs = pool.Select(c => new SelectionCandidateInput(
            c,
            FashionStylistPipeline.EnsureKnownItemIds(c.ItemIds, itemById))).ToArray();

        var adjacentNames = new[] { request.PreviousDayItemIds, request.NextDayItemIds }
            .Where(arr => arr is { Length: > 0 })
            .SelectMany(arr => arr!)
            .Distinct(StringComparer.Ordinal)
            .Select(id => itemById.TryGetValue(id, out var it) ? it.Name : id)
            .ToArray();

        var selection = await pipeline.SelectMultiDayOutfitsAsync(
            new MultiDaySelectionRequest(
                Mode: "weekly_no_repeat",
                StylePreset: request.StylePreset,
                DestinationName: null,
                DestinationSummary: null,
                AlreadyPackedItemNames: null,
                AdjacentItemNames: adjacentNames.Length > 0 ? adjacentNames : null,
                Days: [new MultiDaySelectionDayInput(swapIdx, targetLabel, request.TargetDay.Occasion, request.TargetDay.Note, dayWeather, candInputs)]),
            ct);

        var chosen = selection.Results[0];
        notice = FashionStylistPipeline.CombineNotices(notice, selection.FallbackNotice, null);

        var hasRepeat = (request.PreviousDayItemIds is { Length: > 0 } && HasPrimaryRepeat(request.PreviousDayItemIds, chosen.ItemIds, itemById)) ||
                        (request.NextDayItemIds is { Length: > 0 } && HasPrimaryRepeat(request.NextDayItemIds, chosen.ItemIds, itemById));

        var dayOutfit = new WeeklyDayOutfit(
            request.TargetDay.Date,
            request.TargetDay.Occasion,
            chosen.ItemIds,
            chosen.Explanation,
            chosen.StyleBadges,
            dayWeather,
            hasRepeat);

        return new(dayOutfit, rec.Status, notice, intent.Understood, missing);
    }

    internal static (FashionAiDayPlan[] Days, Dictionary<int, string[]> LockedDays, int SwapIdx) BuildSwapContext(
        string targetLabel,
        string targetOccasion,
        DailyWeatherSummary? dayWeather,
        ParsedDayIntent di,
        string[]? anchorItemIds,
        string[]? previousDayItemIds,
        string[]? nextDayItemIds)
    {
        var days = new List<FashionAiDayPlan>(3);
        var locked = new Dictionary<int, string[]>();

        if (previousDayItemIds is { Length: > 0 })
        {
            locked[days.Count] = previousDayItemIds;
            days.Add(new FashionAiDayPlan("Ngày trước", targetOccasion, new FashionAiWeather(), [], [], null, [], "everyday outfit", []));
        }

        var swapIdx = days.Count;
        days.Add(new FashionAiDayPlan(
            DayLabel: targetLabel,
            Occasion: targetOccasion,
            Weather: FashionStylistPipeline.ToFashionWeather(dayWeather),
            HardRules: di.HardRules,
            DressCodeColors: di.DressCodeColors,
            DressCodeName: di.DressCodeName,
            SoftPreferences: di.SoftPreferences,
            StyleQueryEn: di.StyleQueryEn,
            PinnedItemIds: anchorItemIds ?? [],
            GenderPreference: di.GenderPreference,
            StylePreset: null,
            SlotQueriesEn: di.SlotQueriesEn));

        if (nextDayItemIds is { Length: > 0 })
        {
            locked[days.Count] = nextDayItemIds;
            days.Add(new FashionAiDayPlan("Ngày sau", targetOccasion, new FashionAiWeather(), [], [], null, [], "everyday outfit", []));
        }

        return ([.. days], locked, swapIdx);
    }

    private static bool HasPrimaryRepeat(string[] aIds, string[] bIds, Dictionary<string, OutfitItem> itemById)
    {
        static HashSet<string> Primary(string[] ids, Dictionary<string, OutfitItem> map) =>
            ids.Where(id => map.TryGetValue(id, out var item) && item.Category is "top" or "pants" or "skirt" or "dress")
               .ToHashSet(StringComparer.Ordinal);

        return Primary(aIds, itemById).Overlaps(Primary(bIds, itemById));
    }

    private static string FormatDate(DateOnly date) => date.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture);
}
