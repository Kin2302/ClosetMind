using System.Diagnostics;
using ClosetMind.Application.Abstractions;
using ClosetMind.Application.Exceptions;
using ClosetMind.Application.Models;

namespace ClosetMind.Application.Services;

public sealed class StylistAgentService(
    IDestinationSearchProvider destinationSearch,
    IWeatherProvider weatherProvider,
    FashionStylistPipeline pipeline,
    StylistAgentTools tools,
    TimeProvider time)
{
    public async Task<TravelPackResponse> GenerateTravelPackAsync(TravelPackRequest request, CancellationToken ct)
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

        var cleanConcepts = (request.Concepts ?? [])
            .Where(c => !string.IsNullOrWhiteSpace(c))
            .Select(c => c.Trim())
            .Distinct(StringComparer.OrdinalIgnoreCase)
            .Take(5)
            .ToArray();
        var cleanNeeds = string.IsNullOrWhiteSpace(request.UserNeeds) ? null : request.UserNeeds.Trim();
        var packingMode = string.IsNullOrWhiteSpace(request.PackingMode) ? "balanced" : request.PackingMode;

        // Keep tools referenced cleanly for agent toolset contract.
        _ = tools.GetRegisteredTools();
        var steps = new List<AgentStepTrace>(5);

        // Step 1: Destination context + coordinates
        var destOutcome = await destinationSearch.SearchAsync(
            request.Destination,
            request.Location,
            cleanConcepts,
            cleanNeeds,
            ct,
            request.Days[0].Date,
            request.Days[^1].Date);
        var insight = destOutcome.Insight;

        var destStatus = destOutcome.CacheHit ? "cached" : insight.UsedLiveSearch ? "ok" : "fallback";
        var destSummary = insight.UsedLiveSearch
            ? $"Đã tìm bối cảnh {insight.ResolvedName} ({insight.Sources.Length} nguồn tham khảo)."
            : destOutcome.CacheHit
                ? $"Dùng nhanh dữ liệu đã lưu cho {insight.ResolvedName}."
                : $"Phân tích bối cảnh & mùa đi cho {insight.ResolvedName}.";
        steps.Add(new AgentStepTrace("search_destination_context", "Tra cứu địa danh & bối cảnh", destSummary, destStatus, destOutcome.LatencyMs));

        // Step 2: Weather forecast (or seasonal mode if > 13 days ahead)
        var today = DateOnly.FromDateTime(time.GetUtcNow().UtcDateTime);
        var daysUntilStart = request.Days[0].Date.DayNumber - today.DayNumber;
        var weatherStart = Stopwatch.GetTimestamp();
        WeatherLookupResult weatherResult;
        string weatherMode;
        string weatherStatus;
        string weatherSummary;

        if (daysUntilStart > 13)
        {
            weatherResult = new WeatherLookupResult(new Dictionary<DateOnly, DailyWeatherSummary>(), Unavailable: false);
            weatherMode = "seasonal_climate";
            weatherStatus = "seasonal";
            weatherSummary = $"Chuyến đi khởi hành sau {daysUntilStart} ngày; AI phối theo khí hậu tháng {request.Days[0].Date.Month} tại {insight.ResolvedName}.";
        }
        else
        {
            weatherResult = await weatherProvider.GetDailyForecastAsync(insight.Coordinates, ct);
            var matchedWeatherCount = request.Days.Count(d => weatherResult.ByDate.ContainsKey(d.Date));
            if (insight.Coordinates is null || weatherResult.Unavailable || matchedWeatherCount == 0)
            {
                weatherMode = "seasonal_climate";
                weatherStatus = "fallback";
                weatherSummary = "Chưa có dự báo từng ngày; phối theo khí hậu mùa đi, concept & nhu cầu.";
            }
            else
            {
                weatherMode = "live_forecast";
                weatherStatus = "ok";
                weatherSummary = $"Đã lấy dự báo {matchedWeatherCount}/{request.Days.Count} ngày tại {insight.ResolvedName}.";
            }
        }
        var weatherLatency = Math.Max(0, (int)Math.Round(Stopwatch.GetElapsedTime(weatherStart).TotalMilliseconds));
        steps.Add(new AgentStepTrace("get_weather_forecast", "Kiểm tra thời tiết thực tế", weatherSummary, weatherStatus, weatherLatency));

        // Step 3: 1-shot LLM intent parse (NO wardrobe items sent)
        var intentStart = Stopwatch.GetTimestamp();
        var daySpecs = request.Days.Select(day =>
        {
            weatherResult.ByDate.TryGetValue(day.Date, out var dailyWeather);
            return new IntentDaySpec(TravelPackingAssembler.FormatDate(day.Date), day.Occasion, day.Note, dailyWeather);
        }).ToArray();

        var intent = await pipeline.ParseIntentAsync(
            new IntentParseInput(
                Mode: "travel_capsule",
                StylePreset: request.StylePreset,
                GenderPreference: request.StyleMemory?.GenderPreference,
                PreferredColors: request.StyleMemory?.PreferredColors?.ToArray() ?? [],
                PreferredStyleTags: request.StyleMemory?.PreferredStyleTags?.ToArray() ?? [],
                Destination: new IntentDestinationContext(
                    insight.ResolvedName,
                    insight.VibeSummary,
                    insight.DressEtiquette,
                    cleanConcepts,
                    cleanNeeds,
                    insight.TravelProfile),
                Days: daySpecs),
            ct);
        var intentLatency = Math.Max(0, (int)Math.Round(Stopwatch.GetElapsedTime(intentStart).TotalMilliseconds));
        steps.Add(new AgentStepTrace("filter_wardrobe_for_trip", "Đọc hiểu bối cảnh & nhu cầu chuyến đi", $"Đã chuẩn hóa {intent.Days.Length} ngày theo bối cảnh {insight.ResolvedName}.", "ok", intentLatency));

        // Step 4: Python AI Travel Capsule solver
        var composeStart = Stopwatch.GetTimestamp();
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
            new FashionAiPlanningGoal("travel_capsule", packingMode, [], CandidatePoolSize: 8),
            items,
            request.StyleMemory,
            ct);
        var composeLatency = Math.Max(0, (int)Math.Round(Stopwatch.GetElapsedTime(composeStart).TotalMilliseconds));

        var travelDays = rec.Travel?.Days
            .Where(d => d.Outfit is not null && d.Outfit.ItemIds.Length > 0)
            .OrderBy(d => d.DayIndex)
            .ToArray() ?? [];

        if (travelDays.Length != request.Days.Count)
        {
            var errNotice = FashionStylistPipeline.CombineNotices(rec.Notice, rec.SoftRelaxNote, rec.ConflictNotes);
            throw new AiProviderException(422, errNotice ?? "Tủ đồ hiện chưa đủ món phù hợp để xếp vali cho chuyến đi này.");
        }

        // Step 5: Holistic multi-day selection + explanations via Groq #2
        var itemById = items.ToDictionary(i => i.ItemId, StringComparer.Ordinal);
        var selectionDays = travelDays.Select((d, idx) =>
        {
            var pool = d.Candidates is { Length: > 0 } ? d.Candidates : [d.Outfit!];
            var candInputs = pool.Select(c => new SelectionCandidateInput(
                c,
                FashionStylistPipeline.EnsureKnownItemIds(c.ItemIds, itemById))).ToArray();
            return new MultiDaySelectionDayInput(
                d.DayIndex,
                daySpecs[idx].DayLabel,
                request.Days[idx].Occasion,
                request.Days[idx].Note,
                daySpecs[idx].Weather,
                candInputs);
        }).ToArray();

        var selection = await pipeline.SelectMultiDayOutfitsAsync(
            new MultiDaySelectionRequest(
                Mode: "travel_capsule",
                StylePreset: request.StylePreset,
                DestinationName: insight.ResolvedName,
                DestinationSummary: insight.VibeSummary,
                AlreadyPackedItemNames: null,
                AdjacentItemNames: null,
                Days: selectionDays),
            ct);

        var finalDays = new WeeklyDayOutfit[request.Days.Count];
        var allOrderedItems = new List<OutfitItem>();
        HashSet<string>? prevMainSet = null;

        for (var i = 0; i < request.Days.Count; i++)
        {
            var d = request.Days[i];
            var chosen = selection.Results[i];
            var chosenIds = chosen.ItemIds;
            var chosenItems = FashionStylistPipeline.EnsureKnownItemIds(chosenIds, itemById);
            var currentMainSet = TravelPackingAssembler.ExtractMainItemIds(chosenIds, itemById);
            var hasAdjacentRepeat = prevMainSet is not null && prevMainSet.SetEquals(currentMainSet);
            prevMainSet = currentMainSet;

            finalDays[i] = new WeeklyDayOutfit(
                d.Date,
                d.Occasion,
                chosenIds,
                chosen.Explanation,
                chosen.StyleBadges,
                daySpecs[i].Weather,
                HasAdjacentRepeat: hasAdjacentRepeat);
            allOrderedItems.AddRange(chosenItems);
        }

        var missingAlerts = FashionStylistPipeline.MapMissingAlerts(rec.MissingItemsCIR);
        var missingHints = missingAlerts.Select(m => m.Reason).Take(2).ToArray();
        var packingSummary = TravelPackingAssembler.BuildPackingSummary(finalDays, allOrderedItems, insight, missingHints);

        steps.Add(new AgentStepTrace(
            "compose_travel_capsule",
            "Tối ưu Vali tối giản",
            $"Gom gọn {packingSummary.UniqueItemCount} món cho {finalDays.Length} ngày (tiết kiệm {packingSummary.SavedItemCount} món).",
            "ok",
            composeLatency));

        var travelNotice = TravelPackingAssembler.ComposeTravelNotice(weatherMode == "seasonal_climate", daysUntilStart > 13, packingSummary);
        var notice = FashionStylistPipeline.CombineNotices(travelNotice, rec.SoftRelaxNote, [.. rec.ConflictNotes, .. (string.IsNullOrWhiteSpace(rec.Notice) ? Array.Empty<string>() : [rec.Notice]), .. (string.IsNullOrWhiteSpace(selection.FallbackNotice) ? Array.Empty<string>() : [selection.FallbackNotice])]);

        return new TravelPackResponse(insight, finalDays, packingSummary, [.. steps], rec.Status, notice, intent.Understood, missingAlerts);
    }

    public async Task<TravelSwapDayResponse> SwapTravelDayAsync(TravelSwapDayRequest request, CancellationToken ct)
    {
        ct.ThrowIfCancellationRequested();
        var items = request.Items
            .Where(item => item.Category is not ("unknown" or "accessory"))
            .ToArray();
        if (!OutfitValidation.CanMakeOutfit(items))
            throw new AiProviderException(422, "Tủ chưa đủ nhóm: cần Áo + Quần/Chân váy hoặc Váy liền.");

        if (!OutfitValidation.CanSatisfyAnchors(items, request.TargetDay.AnchorItemIds, out var anchorErr))
            throw new AiProviderException(422, anchorErr!);

        var cleanConcepts = (request.Concepts ?? [])
            .Where(c => !string.IsNullOrWhiteSpace(c))
            .Select(c => c.Trim())
            .Distinct(StringComparer.OrdinalIgnoreCase)
            .Take(5)
            .ToArray();
        var cleanNeeds = string.IsNullOrWhiteSpace(request.UserNeeds) ? null : request.UserNeeds.Trim();
        var packingMode = string.IsNullOrWhiteSpace(request.PackingMode) ? "balanced" : request.PackingMode;

        var weatherStart = Stopwatch.GetTimestamp();
        var weatherResult = await weatherProvider.GetDailyForecastAsync(request.Location, ct);
        weatherResult.ByDate.TryGetValue(request.TargetDay.Date, out var dayWeather);
        var weatherLatency = Math.Max(0, (int)Math.Round(Stopwatch.GetElapsedTime(weatherStart).TotalMilliseconds));

        var targetLabel = TravelPackingAssembler.FormatDate(request.TargetDay.Date);
        var intent = await pipeline.ParseIntentAsync(
            new IntentParseInput(
                Mode: "travel_capsule",
                StylePreset: request.StylePreset,
                GenderPreference: request.StyleMemory?.GenderPreference,
                PreferredColors: request.StyleMemory?.PreferredColors?.ToArray() ?? [],
                PreferredStyleTags: request.StyleMemory?.PreferredStyleTags?.ToArray() ?? [],
                Destination: new IntentDestinationContext(
                    request.Destination.Trim(),
                    request.DestinationSummary?.Trim() ?? "",
                    null,
                    cleanConcepts,
                    cleanNeeds,
                    null),
                Days: [new IntentDaySpec(targetLabel, request.TargetDay.Occasion, request.TargetDay.Note, dayWeather)]),
            ct);

        var (dayPlans, lockedDays, swapIdx) = WeeklyOutfitService.BuildSwapContext(
            targetLabel,
            request.TargetDay.Occasion,
            dayWeather,
            intent.Days[0],
            request.TargetDay.AnchorItemIds,
            request.PreviousDayItemIds,
            request.NextDayItemIds);

        var excluded = request.ExcludedOutfits
            .Prepend(request.CurrentItemIds)
            .Where(ids => ids is { Length: > 0 })
            .ToList();

        var validIdSet = items.Select(i => i.ItemId).ToHashSet(StringComparer.Ordinal);
        var preferredPacked = (request.PreferredPackedItemIds ?? [])
            .Where(validIdSet.Contains)
            .Distinct(StringComparer.Ordinal)
            .Take(30)
            .ToArray();

        var composeStart = Stopwatch.GetTimestamp();
        var rec = await pipeline.RecommendAsync(
            dayPlans,
            new FashionAiPlanningGoal(
                Mode: "travel_capsule",
                PackMode: packingMode,
                ExcludedOutfits: excluded,
                SwapDayIndex: swapIdx,
                LockedDays: lockedDays,
                PreferredPackedItemIds: preferredPacked,
                CandidatePoolSize: 8),
            items,
            request.StyleMemory,
            ct);
        var composeLatency = Math.Max(0, (int)Math.Round(Stopwatch.GetElapsedTime(composeStart).TotalMilliseconds));

        var targetDayResult = rec.Travel?.Days.FirstOrDefault(d => d.DayIndex == swapIdx);
        var targetOutfit = targetDayResult?.Outfit;
        var hasNewOutfit = rec.Status != "exhausted" && targetOutfit is not null && targetOutfit.ItemIds.Length > 0;

        var steps = new[]
        {
            new AgentStepTrace(
                "get_weather_forecast",
                "Kiểm tra thời tiết ngày đổi",
                dayWeather is not null ? $"Đã cập nhật thời tiết ngày {targetLabel}." : "Không có dữ liệu thời tiết mới; ưu tiên giữ gọn vali.",
                dayWeather is not null ? "ok" : "fallback",
                weatherLatency),
            new AgentStepTrace(
                "compose_travel_capsule",
                "Đổi bộ ưu tiên đồ sẵn trong vali",
                hasNewOutfit ? "Đã chọn được bộ phối mới ưu tiên dùng lại đồ sẵn trong vali." : "Đã hết phương án phối mới khác với các bộ đã xem cho ngày này.",
                "ok",
                composeLatency)
        };

        var missing = FashionStylistPipeline.MapMissingAlerts(rec.MissingItemsCIR);
        var weatherNotice = request.Location is not null && weatherResult.Unavailable
            ? "Không lấy được dự báo thời tiết lúc này; ngày này được phối theo dịp mặc và đồ sẵn trong vali."
            : null;
        var notice = FashionStylistPipeline.CombineNotices(weatherNotice, rec.SoftRelaxNote, [.. rec.ConflictNotes, .. (string.IsNullOrWhiteSpace(rec.Notice) ? Array.Empty<string>() : [rec.Notice])]);

        if (!hasNewOutfit)
            return new TravelSwapDayResponse(null, steps, "exhausted", notice ?? "Đã hết phương án phối mới khác với các bộ đã xem cho ngày này.", intent.Understood, missing);

        var itemById = items.ToDictionary(i => i.ItemId, StringComparer.Ordinal);
        var pool = targetDayResult!.Candidates is { Length: > 0 } ? targetDayResult.Candidates : [targetOutfit!];
        var candInputs = pool.Select(c => new SelectionCandidateInput(
            c,
            FashionStylistPipeline.EnsureKnownItemIds(c.ItemIds, itemById))).ToArray();

        var packedNames = preferredPacked
            .Select(id => itemById.TryGetValue(id, out var it) ? it.Name : id)
            .ToArray();
        var adjacentNames = new[] { request.PreviousDayItemIds, request.NextDayItemIds }
            .Where(arr => arr is { Length: > 0 })
            .SelectMany(arr => arr!)
            .Distinct(StringComparer.Ordinal)
            .Select(id => itemById.TryGetValue(id, out var it) ? it.Name : id)
            .ToArray();

        var selection = await pipeline.SelectMultiDayOutfitsAsync(
            new MultiDaySelectionRequest(
                Mode: "travel_capsule",
                StylePreset: request.StylePreset,
                DestinationName: request.Destination.Trim(),
                DestinationSummary: request.DestinationSummary?.Trim(),
                AlreadyPackedItemNames: packedNames.Length > 0 ? packedNames : null,
                AdjacentItemNames: adjacentNames.Length > 0 ? adjacentNames : null,
                Days: [new MultiDaySelectionDayInput(swapIdx, targetLabel, request.TargetDay.Occasion, request.TargetDay.Note, dayWeather, candInputs)]),
            ct);

        var chosen = selection.Results[0];
        notice = FashionStylistPipeline.CombineNotices(notice, selection.FallbackNotice, null);

        var currentMainSet = TravelPackingAssembler.ExtractMainItemIds(chosen.ItemIds, itemById);
        var prevMainSet = request.PreviousDayItemIds is { Length: > 0 }
            ? TravelPackingAssembler.ExtractMainItemIds(request.PreviousDayItemIds, itemById)
            : null;
        var nextMainSet = request.NextDayItemIds is { Length: > 0 }
            ? TravelPackingAssembler.ExtractMainItemIds(request.NextDayItemIds, itemById)
            : null;
        var hasRepeat = (prevMainSet is not null && prevMainSet.SetEquals(currentMainSet)) ||
                        (nextMainSet is not null && nextMainSet.SetEquals(currentMainSet));

        var dayOutfit = new WeeklyDayOutfit(
            request.TargetDay.Date,
            request.TargetDay.Occasion,
            chosen.ItemIds,
            chosen.Explanation,
            chosen.StyleBadges,
            dayWeather,
            HasAdjacentRepeat: hasRepeat);

        return new TravelSwapDayResponse(dayOutfit, steps, rec.Status, notice, intent.Understood, missing);
    }
}
