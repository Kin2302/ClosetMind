using System.Diagnostics;
using System.Text.Json;
using ClosetMind.Application.Abstractions;
using ClosetMind.Application.Exceptions;
using ClosetMind.Application.Models;
using ClosetMind.Application.Options;
using Microsoft.Extensions.AI;
using Microsoft.Extensions.Options;

namespace ClosetMind.Application.Services;

public sealed class StylistAgentService(
    IChatClient chatClient,
    IDestinationSearchProvider destinationSearch,
    IWeatherProvider weatherProvider,
    FashionPlaybookStore playbook,
    StylistAgentTools tools,
    TimeProvider time,
    IOptions<LlmOptions> llmOptions)
{
    private static readonly JsonSerializerOptions Json = new(JsonSerializerDefaults.Web);

    private sealed record SwapCandidate(string[]? ItemIds, string? Explanation);

    public async Task<TravelPackResponse> GenerateTravelPackAsync(TravelPackRequest request, CancellationToken ct)
    {
        ct.ThrowIfCancellationRequested();
        var items = request.Items.Where(item => item.Category != "unknown").ToArray();
        if (!OutfitValidation.CanMakeOutfit(items))
            throw new AiProviderException(422, "Tủ chưa đủ nhóm: cần Áo + Quần/Chân váy hoặc Váy liền + Giày.");

        var cleanConcepts = (request.Concepts ?? [])
            .Where(c => !string.IsNullOrWhiteSpace(c))
            .Select(c => c.Trim())
            .Distinct(StringComparer.OrdinalIgnoreCase)
            .Take(5)
            .ToArray();
        var cleanNeeds = string.IsNullOrWhiteSpace(request.UserNeeds) ? null : request.UserNeeds.Trim();
        var packingMode = string.IsNullOrWhiteSpace(request.PackingMode) ? "balanced" : request.PackingMode;

        var intentByDate = new Dictionary<DateOnly, GenderIntent>();
        var eligibleByDate = new Dictionary<DateOnly, OutfitItem[]>();
        var anchorsByDate = new Dictionary<DateOnly, string[]?>();
        foreach (var day in request.Days)
        {
            var combinedIntentText = string.Join(" ", new[] { cleanNeeds, day.Note }.Where(s => !string.IsNullOrWhiteSpace(s)));
            var intent = WardrobeContextBuilder.ResolveGenderIntent(combinedIntentText, request.StyleMemory?.GenderPreference);
            var eligible = WeeklyOutfitGuardrails.FilterEligibleItems(items, intent);
            if (!OutfitValidation.CanMakeOutfit(eligible))
            {
                var msg = intent switch
                {
                    GenderIntent.Men => "Tủ hiện chưa đủ món đồ nam phù hợp cho chuyến đi (cần ít nhất Áo + Quần).",
                    GenderIntent.Women => "Tủ hiện chưa đủ món đồ nữ phù hợp cho chuyến đi (cần Áo + Quần/Chân váy hoặc Váy liền + Giày).",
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

        var steps = new List<AgentStepTrace>(5);

        // Step 1: Search destination context + coordinates (seasonal month-aware)
        var destOutcome = await destinationSearch.SearchAsync(
            request.Destination,
            request.Location,
            cleanConcepts,
            cleanNeeds,
            ct,
            request.Days[0].Date,
            request.Days[^1].Date);
        var insight = destOutcome.Insight;

        var destStatus = destOutcome.CacheHit
            ? "cached"
            : insight.UsedLiveSearch
                ? "ok"
                : "fallback";
        var destSummary = insight.UsedLiveSearch
            ? $"Đã tìm bối cảnh {insight.ResolvedName} ({insight.Sources.Length} nguồn tham khảo)."
            : destOutcome.CacheHit
                ? $"Dùng nhanh dữ liệu đã lưu cho {insight.ResolvedName}."
                : $"Phân tích bối cảnh & mùa đi cho {insight.ResolvedName}.";
        steps.Add(new AgentStepTrace("search_destination_context", "Tra cứu địa danh & bối cảnh", destSummary, destStatus, destOutcome.LatencyMs));

        // Step 2: Check weather forecast (or seasonal climate mode if trip > 14 days ahead)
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

        // Step 3: Filter wardrobe & build system context
        var filterStart = Stopwatch.GetTimestamp();
        var promptItems = eligibleByDate.Values
            .SelectMany(list => list)
            .DistinctBy(item => item.ItemId, StringComparer.Ordinal)
            .ToArray();
        var guidance = playbook.BuildPromptGuidance(request.StylePreset);
        var styleMemory = OutfitValidation.FilterStyleMemory(request.StyleMemory, promptItems);
        var eligibleMapByDate = eligibleByDate.ToDictionary(
            kv => kv.Key,
            kv => kv.Value.ToDictionary(item => item.ItemId, StringComparer.Ordinal));
        var filterLatency = Math.Max(0, (int)Math.Round(Stopwatch.GetElapsedTime(filterStart).TotalMilliseconds));
        var conceptDesc = cleanConcepts.Length > 0 ? string.Join(", ", cleanConcepts) : "tối giản linh hoạt";
        steps.Add(new AgentStepTrace(
            "filter_wardrobe_for_trip",
            "Lọc tủ đồ theo nhu cầu & phong cách",
            $"Sàng lọc {promptItems.Length} món hợp lệ theo concept {conceptDesc}.",
            "ok",
            filterLatency));

        // Step 4: Round 1 — Compose travel capsule via Microsoft.Extensions.AI IChatClient
        var composeStart = Stopwatch.GetTimestamp();
        var daySpecs = request.Days.Select(day =>
        {
            weatherResult.ByDate.TryGetValue(day.Date, out var dailyWeather);
            return new
            {
                date = TravelPackingAssembler.FormatDate(day.Date),
                day.Occasion,
                occasionLabelVi = WardrobeContextBuilder.OccasionLabelVi(day.Occasion),
                note = string.IsNullOrWhiteSpace(day.Note) ? null : day.Note.Trim(),
                anchorItemIds = day.AnchorItemIds is { Length: > 0 } ? day.AnchorItemIds : null,
                genderConstraint = WeeklyOutfitGuardrails.GenderConstraintLabel(intentByDate[day.Date]),
                weather = WardrobeContextBuilder.BuildWeatherPromptObject(dailyWeather)
            };
        }).ToArray();

        var expectedDates = request.Days.Select(d => TravelPackingAssembler.FormatDate(d.Date)).ToArray();
        var destinationContextObj = new
        {
            destination = insight.ResolvedName,
            country = insight.Country,
            concepts = cleanConcepts,
            userNeeds = cleanNeeds,
            vibeSummary = insight.VibeSummary,
            dressEtiquette = insight.DressEtiquette,
            travelProfile = insight.TravelProfile
        };
        var seasonContext = WardrobeContextBuilder.BuildSeasonContext(request.Days[0].Date, request.Days[^1].Date, today, weatherMode);
        var wardrobeSummary = WardrobeContextBuilder.BuildWardrobeSummary(promptItems, today);

        var userContent = JsonSerializer.Serialize(new
        {
            destinationContext = destinationContextObj,
            seasonContext,
            packingMode,
            stylePreset = guidance.StylePreset,
            fashionPlaybook = new
            {
                coreRules = guidance.CoreRules,
                selectedPreset = new { guidance.LabelVi, guidance.Summary }
            },
            styleMemory,
            wardrobeSummary,
            days = daySpecs,
            items = promptItems.Select(i => WardrobeContextBuilder.ToEnrichedPromptItem(i, today)).ToArray()
        }, Json);

        if (userContent.Length > 65_536)
            throw new AiProviderException(400, "Dữ liệu tủ đồ gửi lên quá dài. Vui lòng rút gọn ghi chú hoặc mô tả món đồ.");

        var schema = StylistPromptBuilder.BuildTravelDaysSchema(expectedDates, promptItems, isCritique: false);
        var content = await CompleteWithChatClientAsync(
            "travel_pack",
            StylistPromptBuilder.TravelRound1SystemPrompt,
            userContent,
            schema,
            4096,
            LlmReasoningEffort.Medium,
            LlmTaskRole.Primary,
            ct);

        try
        {
            var parsedByDate = new Dictionary<DateOnly, TravelValidCandidate>();
            TravelPackingAssembler.TryMergeValidDays(content, eligibleMapByDate, anchorsByDate, parsedByDate);
            var missingHints = TravelPackingAssembler.ExtractMissingItemHints(content);

            var missingDays = request.Days.Where(d => !parsedByDate.ContainsKey(d.Date)).ToArray();
            if (missingDays.Length > 0)
            {
                var repairDates = missingDays.Select(d => TravelPackingAssembler.FormatDate(d.Date)).ToArray();
                var repairDaySpecs = daySpecs.Where(spec => repairDates.Contains(spec.date, StringComparer.Ordinal)).ToArray();
                var repairItems = missingDays
                    .SelectMany(d => eligibleByDate[d.Date])
                    .DistinctBy(item => item.ItemId, StringComparer.Ordinal)
                    .ToArray();
                var repairStyleMemory = OutfitValidation.FilterStyleMemory(request.StyleMemory, repairItems);
                var alreadyPackedIds = parsedByDate.Values
                    .SelectMany(v => v.ItemIds)
                    .Distinct(StringComparer.Ordinal)
                    .ToArray();

                var repairUserContent = JsonSerializer.Serialize(new
                {
                    destinationContext = destinationContextObj,
                    seasonContext,
                    packingMode,
                    stylePreset = guidance.StylePreset,
                    fashionPlaybook = new
                    {
                        coreRules = guidance.CoreRules,
                        selectedPreset = new { guidance.LabelVi, guidance.Summary }
                    },
                    styleMemory = repairStyleMemory,
                    alreadyPackedItemIds = alreadyPackedIds,
                    days = repairDaySpecs,
                    items = repairItems.Select(i => WardrobeContextBuilder.ToEnrichedPromptItem(i, today)).ToArray()
                }, Json);

                if (repairUserContent.Length > 65_536)
                    throw new JsonException();

                var repairSchema = StylistPromptBuilder.BuildTravelDaysSchema(repairDates, repairItems, isCritique: false);
                var repairContent = await CompleteWithChatClientAsync(
                    "travel_pack_repair",
                    StylistPromptBuilder.TravelRound1SystemPrompt,
                    repairUserContent,
                    repairSchema,
                    Math.Min(2560, 512 * missingDays.Length + 768),
                    LlmReasoningEffort.Medium,
                    LlmTaskRole.Primary,
                    ct);
                TravelPackingAssembler.TryMergeValidDays(repairContent, eligibleMapByDate, anchorsByDate, parsedByDate);
            }

            if (parsedByDate.Count != request.Days.Count || request.Days.Any(d => !parsedByDate.ContainsKey(d.Date)))
                throw new JsonException();

            var composeLatency = Math.Max(0, (int)Math.Round(Stopwatch.GetElapsedTime(composeStart).TotalMilliseconds));

            // Step 5: Round 2 — Lead Travel Stylist Critique & Capsule Refinement
            AgentStepTrace? reviewStep = null;
            if (llmOptions.Value.EnableSecondPassReview)
            {
                var reviewStart = Stopwatch.GetTimestamp();
                var (refinedDays, refinedHints) = await TryCritiqueTravelPackAsync(
                    request,
                    parsedByDate,
                    destinationContextObj,
                    seasonContext,
                    packingMode,
                    guidance,
                    styleMemory,
                    wardrobeSummary,
                    daySpecs,
                    expectedDates,
                    promptItems,
                    eligibleMapByDate,
                    anchorsByDate,
                    today,
                    ct);
                var reviewLatency = Math.Max(0, (int)Math.Round(Stopwatch.GetElapsedTime(reviewStart).TotalMilliseconds));
                if (refinedDays is not null)
                {
                    parsedByDate = refinedDays;
                    if (refinedHints.Length > 0) missingHints = refinedHints;
                    reviewStep = new AgentStepTrace(
                        "review_travel_capsule",
                        "Stylist trưởng rà soát & tối ưu",
                        "Đã tinh chỉnh phối màu, bối cảnh địa điểm và độ gọn vali.",
                        "ok",
                        reviewLatency);
                }
                else
                {
                    reviewStep = new AgentStepTrace(
                        "review_travel_capsule",
                        "Stylist trưởng rà soát & tối ưu",
                        "Giữ nguyên bản phối hợp lệ từ vòng lập kế hoạch.",
                        "fallback",
                        reviewLatency);
                }
            }

            var finalDays = new WeeklyDayOutfit[request.Days.Count];
            var allOrderedItems = new List<OutfitItem>();
            var fullItemMap = promptItems.ToDictionary(i => i.ItemId, StringComparer.Ordinal);
            HashSet<string>? prevMainSet = null;

            for (var i = 0; i < request.Days.Count; i++)
            {
                var d = request.Days[i];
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

                var currentMainSet = TravelPackingAssembler.ExtractMainItemIds(candidate.ItemIds, fullItemMap);
                var hasAdjacentRepeat = prevMainSet is not null && prevMainSet.SetEquals(currentMainSet);
                prevMainSet = currentMainSet;

                finalDays[i] = new WeeklyDayOutfit(
                    d.Date,
                    d.Occasion,
                    candidate.ItemIds,
                    safeExplanation,
                    safeBadges,
                    dailyWeather,
                    HasAdjacentRepeat: hasAdjacentRepeat);
                allOrderedItems.AddRange(candidate.Items);
            }

            var packingSummary = TravelPackingAssembler.BuildPackingSummary(finalDays, allOrderedItems, insight, missingHints);
            steps.Add(new AgentStepTrace(
                "compose_travel_capsule",
                "Tối ưu Vali tối giản",
                $"Gom gọn {packingSummary.UniqueItemCount} món cho {finalDays.Length} ngày (tiết kiệm {packingSummary.SavedItemCount} món).",
                "ok",
                composeLatency));
            if (reviewStep is not null)
                steps.Add(reviewStep);

            var notice = TravelPackingAssembler.ComposeTravelNotice(weatherMode == "seasonal_climate", daysUntilStart > 13, packingSummary);
            return new TravelPackResponse(insight, finalDays, packingSummary, [.. steps], "ok", notice);
        }
        catch (Exception error) when (error is JsonException or KeyNotFoundException or InvalidOperationException or IndexOutOfRangeException or ArgumentException)
        {
            throw new AiProviderException(502, "AI trả kế hoạch xếp vali không hợp lệ. Bạn có thể thử lại.");
        }
    }

    private async Task<(Dictionary<DateOnly, TravelValidCandidate>? Days, string[] Hints)> TryCritiqueTravelPackAsync(
        TravelPackRequest request,
        Dictionary<DateOnly, TravelValidCandidate> draftByDate,
        object destinationContextObj,
        object seasonContext,
        string packingMode,
        PlaybookPromptGuidance guidance,
        object? styleMemory,
        object wardrobeSummary,
        object[] daySpecs,
        string[] expectedDates,
        OutfitItem[] promptItems,
        Dictionary<DateOnly, Dictionary<string, OutfitItem>> eligibleMapByDate,
        Dictionary<DateOnly, string[]?> anchorsByDate,
        DateOnly today,
        CancellationToken ct)
    {
        try
        {
            var draftPayload = request.Days.Select(d => new
            {
                date = TravelPackingAssembler.FormatDate(d.Date),
                itemIds = draftByDate[d.Date].ItemIds,
                itemNames = draftByDate[d.Date].Items.Select(i => i.Name).ToArray(),
                explanation = draftByDate[d.Date].Explanation,
                styleBadges = draftByDate[d.Date].StyleBadges
            }).ToArray();

            var critiqueUserContent = JsonSerializer.Serialize(new
            {
                destinationContext = destinationContextObj,
                seasonContext,
                packingMode,
                stylePreset = guidance.StylePreset,
                fashionPlaybook = new
                {
                    coreRules = guidance.CoreRules,
                    selectedPreset = new { guidance.LabelVi, guidance.Summary }
                },
                styleMemory,
                wardrobeSummary,
                days = daySpecs,
                draftPlan = draftPayload,
                items = promptItems.Select(i => WardrobeContextBuilder.ToEnrichedPromptItem(i, today)).ToArray()
            }, Json);

            if (critiqueUserContent.Length > 65_536)
                return (null, []);

            using var critiqueCts = CancellationTokenSource.CreateLinkedTokenSource(ct);
            critiqueCts.CancelAfter(TimeSpan.FromSeconds(25));

            var schema = StylistPromptBuilder.BuildTravelDaysSchema(expectedDates, promptItems, isCritique: true);
            var content = await CompleteWithChatClientAsync(
                "travel_pack_critique",
                StylistPromptBuilder.TravelRound2CritiquePrompt,
                critiqueUserContent,
                schema,
                4096,
                LlmReasoningEffort.Low,
                LlmTaskRole.Critique,
                critiqueCts.Token);

            var refined = new Dictionary<DateOnly, TravelValidCandidate>();
            TravelPackingAssembler.TryMergeValidDays(content, eligibleMapByDate, anchorsByDate, refined);
            if (refined.Count != request.Days.Count || request.Days.Any(d => !refined.ContainsKey(d.Date)))
                return (null, []);

            return (refined, TravelPackingAssembler.ExtractMissingItemHints(content));
        }
        catch (OperationCanceledException) when (ct.IsCancellationRequested)
        {
            throw;
        }
        catch
        {
            return (null, []);
        }
    }

    public async Task<TravelSwapDayResponse> SwapTravelDayAsync(TravelSwapDayRequest request, CancellationToken ct)
    {
        ct.ThrowIfCancellationRequested();
        var items = request.Items.Where(item => item.Category != "unknown").ToArray();
        if (!OutfitValidation.CanMakeOutfit(items))
            throw new AiProviderException(422, "Tủ chưa đủ nhóm: cần Áo + Quần/Chân váy hoặc Váy liền + Giày.");

        var cleanConcepts = (request.Concepts ?? [])
            .Where(c => !string.IsNullOrWhiteSpace(c))
            .Select(c => c.Trim())
            .Distinct(StringComparer.OrdinalIgnoreCase)
            .Take(5)
            .ToArray();
        var cleanNeeds = string.IsNullOrWhiteSpace(request.UserNeeds) ? null : request.UserNeeds.Trim();
        var packingMode = string.IsNullOrWhiteSpace(request.PackingMode) ? "balanced" : request.PackingMode;

        var combinedIntentText = string.Join(" ", new[] { cleanNeeds, request.TargetDay.Note }.Where(s => !string.IsNullOrWhiteSpace(s)));
        var targetIntent = WardrobeContextBuilder.ResolveGenderIntent(combinedIntentText, request.StyleMemory?.GenderPreference);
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

        var weatherStart = Stopwatch.GetTimestamp();
        var weatherResult = await weatherProvider.GetDailyForecastAsync(request.Location, ct);
        weatherResult.ByDate.TryGetValue(request.TargetDay.Date, out var dayWeather);
        var weatherLatency = Math.Max(0, (int)Math.Round(Stopwatch.GetElapsedTime(weatherStart).TotalMilliseconds));

        var guidance = playbook.BuildPromptGuidance(request.StylePreset);
        var styleMemory = OutfitValidation.FilterStyleMemory(request.StyleMemory, eligibleItems);
        var allItemMap = items.ToDictionary(item => item.ItemId, StringComparer.Ordinal);
        var eligibleItemMap = eligibleItems.ToDictionary(item => item.ItemId, StringComparer.Ordinal);
        var today = DateOnly.FromDateTime(time.GetUtcNow().UtcDateTime);

        var excludedMainSets = new List<HashSet<string>>();
        var excludedForPrompt = new List<string[]>();
        foreach (var rawIds in request.ExcludedOutfits.Prepend(request.CurrentItemIds))
        {
            var main = TravelPackingAssembler.ExtractMainItemIds(rawIds, allItemMap);
            if (main.Count < 2 || excludedMainSets.Any(prev => prev.SetEquals(main))) continue;
            excludedMainSets.Add(main);
            excludedForPrompt.Add(main.ToArray());
        }

        var prevMainSet = request.PreviousDayItemIds is { Length: > 0 }
            ? TravelPackingAssembler.ExtractMainItemIds(request.PreviousDayItemIds, allItemMap)
            : null;
        var nextMainSet = request.NextDayItemIds is { Length: > 0 }
            ? TravelPackingAssembler.ExtractMainItemIds(request.NextDayItemIds, allItemMap)
            : null;

        var adjacentPrimaryIds = new HashSet<string>(StringComparer.Ordinal);
        foreach (var id in (request.PreviousDayItemIds ?? []).Concat(request.NextDayItemIds ?? []))
        {
            if (allItemMap.TryGetValue(id, out var item) &&
                item.Category is "top" or "pants" or "skirt" or "dress")
                adjacentPrimaryIds.Add(id);
        }

        var preferredPacked = (request.PreferredPackedItemIds ?? [])
            .Where(eligibleItemMap.ContainsKey)
            .Distinct(StringComparer.Ordinal)
            .ToArray();
        var preferredSet = preferredPacked.ToHashSet(StringComparer.Ordinal);

        var userContent = JsonSerializer.Serialize(new
        {
            destinationContext = new
            {
                destination = request.Destination.Trim(),
                concepts = cleanConcepts,
                userNeeds = cleanNeeds,
                summary = string.IsNullOrWhiteSpace(request.DestinationSummary) ? null : request.DestinationSummary.Trim()
            },
            packingMode,
            targetDay = new
            {
                date = TravelPackingAssembler.FormatDate(request.TargetDay.Date),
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
            preferredPackedItemIds = preferredPacked,
            adjacentDayPrimaryItemIds = adjacentPrimaryIds.ToArray(),
            excludedOutfits = excludedForPrompt,
            items = eligibleItems.Select(i => WardrobeContextBuilder.ToEnrichedPromptItem(i, today)).ToArray()
        }, Json);

        if (userContent.Length > 65_536)
            throw new AiProviderException(400, "Dữ liệu tủ đồ gửi lên quá dài. Vui lòng rút gọn ghi chú hoặc mô tả món đồ.");

        var schema = StylistPromptBuilder.BuildSwapCandidatesSchema(eligibleItems);
        var composeStart = Stopwatch.GetTimestamp();
        var content = await CompleteWithChatClientAsync(
            "travel_swap_day",
            StylistPromptBuilder.TravelSwapSystemPrompt,
            userContent,
            schema,
            3072,
            LlmReasoningEffort.Medium,
            LlmTaskRole.Primary,
            ct);

        try
        {
            using var result = JsonDocument.Parse(content);
            var rawCandidates = result.RootElement.GetProperty("candidates");
            if (rawCandidates.ValueKind != JsonValueKind.Array)
                throw new JsonException();

            var validNew = new List<TravelValidCandidate>();
            var seenMain = excludedMainSets.Select(set => new HashSet<string>(set, StringComparer.Ordinal)).ToList();
            var hasAnyStructurallyValid = false;

            foreach (var entry in rawCandidates.EnumerateArray())
            {
                SwapCandidate? candidate;
                try { candidate = entry.Deserialize<SwapCandidate>(Json); }
                catch (JsonException) { continue; }

                if (candidate is null ||
                    !TravelPackingAssembler.TryValidateCandidate(candidate.ItemIds, candidate.Explanation, entry, eligibleItemMap, request.TargetDay.AnchorItemIds, out var valid))
                    continue;

                hasAnyStructurallyValid = true;
                var mainSet = TravelPackingAssembler.ExtractMainItemIds(valid.ItemIds, eligibleItemMap);
                if (seenMain.Any(prev => prev.SetEquals(mainSet)))
                    continue;

                seenMain.Add(mainSet);
                validNew.Add(valid);
            }

            if (rawCandidates.GetArrayLength() > 0 && !hasAnyStructurallyValid)
                throw new JsonException();

            var composeLatency = Math.Max(0, (int)Math.Round(Stopwatch.GetElapsedTime(composeStart).TotalMilliseconds));
            var steps = new[]
            {
                new AgentStepTrace(
                    "get_weather_forecast",
                    "Kiểm tra thời tiết ngày đổi",
                    dayWeather is not null ? $"Đã cập nhật thời tiết ngày {TravelPackingAssembler.FormatDate(request.TargetDay.Date)}." : "Không có dữ liệu thời tiết mới; ưu tiên giữ gọn vali.",
                    dayWeather is not null ? "ok" : "fallback",
                    weatherLatency),
                new AgentStepTrace(
                    "compose_travel_capsule",
                    "Đổi bộ ưu tiên đồ sẵn trong vali",
                    validNew.Count > 0 ? "Đã chọn được bộ phối mới ưu tiên dùng lại đồ sẵn trong vali." : "Chưa còn bộ mới khác hẳn mà vẫn giữ đồ phù hợp.",
                    "ok",
                    composeLatency)
            };

            if (validNew.Count == 0)
            {
                return new TravelSwapDayResponse(
                    Day: null,
                    AgentSteps: steps,
                    Status: "no_more_options",
                    Notice: "Đã hết phương án phối mới khác với các bộ đã xem cho ngày này.");
            }

            var chosen = validNew
                .Select((c, idx) =>
                {
                    var mainSet = TravelPackingAssembler.ExtractMainItemIds(c.ItemIds, eligibleItemMap);
                    var repeatsAdjacentFull = (prevMainSet is not null && prevMainSet.SetEquals(mainSet)) ||
                                              (nextMainSet is not null && nextMainSet.SetEquals(mainSet));
                    var packedOverlap = packingMode == "variety" ? 0 : c.ItemIds.Count(preferredSet.Contains);
                    return (Candidate: c, RepeatsAdjacentFull: repeatsAdjacentFull, PackedOverlap: packedOverlap, Index: idx);
                })
                .OrderBy(x => x.RepeatsAdjacentFull ? 1 : 0)
                .ThenByDescending(x => x.PackedOverlap)
                .ThenBy(x => x.Index)
                .First();

            var safeExplanation = WeeklyOutfitGuardrails.EnsureGroundedExplanation(
                chosen.Candidate.Explanation,
                chosen.Candidate.Items,
                request.TargetDay.Occasion,
                guidance,
                dayWeather);
            var safeBadges = WeeklyOutfitGuardrails.FilterGroundedStyleBadges(
                chosen.Candidate.StyleBadges,
                chosen.Candidate.Items,
                dayWeather);

            var dayOutfit = new WeeklyDayOutfit(
                request.TargetDay.Date,
                request.TargetDay.Occasion,
                chosen.Candidate.ItemIds,
                safeExplanation,
                safeBadges,
                dayWeather,
                HasAdjacentRepeat: chosen.RepeatsAdjacentFull);

            var notice = request.Location is not null && weatherResult.Unavailable
                ? "Không lấy được dự báo thời tiết lúc này; ngày này được phối theo dịp mặc và đồ sẵn trong vali."
                : null;

            return new TravelSwapDayResponse(dayOutfit, steps, "ok", notice);
        }
        catch (Exception error) when (error is JsonException or KeyNotFoundException or InvalidOperationException or IndexOutOfRangeException or ArgumentException)
        {
            throw new AiProviderException(502, "AI trả bộ đồ thay thế không hợp lệ. Bạn có thể thử lại.");
        }
    }

    private async Task<string> CompleteWithChatClientAsync(
        string schemaName,
        string systemPrompt,
        string userContent,
        object jsonSchema,
        int maxOutputTokens,
        LlmReasoningEffort reasoningEffort,
        LlmTaskRole taskRole,
        CancellationToken ct)
    {
        var messages = new[]
        {
            new ChatMessage(ChatRole.System, systemPrompt),
            new ChatMessage(ChatRole.User, userContent)
        };

        var options = new ChatOptions
        {
            MaxOutputTokens = maxOutputTokens,
            Tools = [.. tools.GetRegisteredTools()],
            AdditionalProperties = new AdditionalPropertiesDictionary
            {
                ["schemaName"] = schemaName,
                ["jsonSchema"] = jsonSchema,
                ["maxOutputTokens"] = maxOutputTokens,
                ["reasoningEffort"] = reasoningEffort,
                ["taskRole"] = taskRole
            }
        };

        var response = await chatClient.GetResponseAsync(messages, options, ct);
        return response.Text;
    }
}
