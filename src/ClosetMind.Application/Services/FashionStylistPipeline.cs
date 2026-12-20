using System.Text.Json;
using ClosetMind.Application.Abstractions;
using ClosetMind.Application.Exceptions;
using ClosetMind.Application.Models;

namespace ClosetMind.Application.Services;

public sealed record IntentDaySpec(
    string DayLabel,
    string Occasion,
    string? Note,
    DailyWeatherSummary? Weather);

public sealed record IntentDestinationContext(
    string Destination,
    string VibeSummary,
    string? DressEtiquette,
    string[] Concepts,
    string? UserNeeds,
    DestinationTravelProfile? TravelProfile);

public sealed record IntentParseInput(
    string Mode,
    string? StylePreset,
    string? GenderPreference,
    string[] PreferredColors,
    string[] PreferredStyleTags,
    IntentDestinationContext? Destination,
    IntentDaySpec[] Days);

public sealed record ParsedDayIntent(
    FashionAiRule[] HardRules,
    string[] DressCodeColors,
    string? DressCodeName,
    FashionAiSoftPreference[] SoftPreferences,
    string StyleQueryEn,
    string GenderPreference,
    Dictionary<string, string>? SlotQueriesEn = null);

public sealed record IntentParseOutput(
    string[] Understood,
    ParsedDayIntent[] Days);

public sealed record SelectionCandidateInput(
    FashionAiOutfitCandidate Candidate,
    OutfitItem[] Items);

public sealed record SingleSelectionRequest(
    string Occasion,
    string? Preferences,
    string? StylePreset,
    DailyWeatherSummary? Weather,
    SelectionCandidateInput[] Candidates);

public sealed record SelectedOutfitResult(
    string[] ItemIds,
    string Explanation,
    string[] StyleBadges);

public sealed record MultiDaySelectionDayInput(
    int DayIndex,
    string DayLabel,
    string Occasion,
    string? Note,
    DailyWeatherSummary? Weather,
    SelectionCandidateInput[] Candidates);

public sealed record MultiDaySelectionRequest(
    string Mode,
    string? StylePreset,
    string? DestinationName,
    string? DestinationSummary,
    string[]? AlreadyPackedItemNames,
    string[]? AdjacentItemNames,
    MultiDaySelectionDayInput[] Days);

public sealed record SelectionOutcome<T>(
    T[] Results,
    string? FallbackNotice = null);

public sealed class FashionStylistPipeline(
    ILlmChatOrchestrator llm,
    IFashionAiClient fashionAi,
    FashionPlaybookStore playbook,
    TimeProvider time)
{
    private static readonly JsonSerializerOptions Json = new(JsonSerializerDefaults.Web);

    private sealed record IntentRuleWire(string? Mode, string? Category, string? Field, string? Value);
    private sealed record IntentSoftWire(string? Direction, string? Field, string? Value, double? Weight);
    private sealed record SlotQueriesWire(string? Top, string? Bottom, string? Dress, string? Shoes, string? Outerwear);
    private sealed record IntentDayWire(
        IntentRuleWire[]? HardRules,
        string[]? DressCodeColors,
        string? DressCodeName,
        IntentSoftWire[]? SoftPreferences,
        string? StyleQueryEn,
        SlotQueriesWire? SlotQueriesEn,
        string? GenderPreference);
    private sealed record IntentWire(string[]? Understood, IntentDayWire[]? Days);

    private sealed record SelectSingleItemWire(int CandidateIndex, string? Explanation, string[]? StyleBadges);
    private sealed record SelectSingleWire(SelectSingleItemWire[]? Selected);

    private sealed record SelectMultiDayItemWire(int DayIndex, int CandidateIndex, string? Explanation, string[]? StyleBadges);
    private sealed record SelectMultiDayWire(SelectMultiDayItemWire[]? Days);

    public IntentParseOutput BuildFastDayIntent(IntentParseInput input)
    {
        var guidance = playbook.BuildPromptGuidance(input.StylePreset);
        var gender = input.GenderPreference is "men" or "women" ? input.GenderPreference : "any";
        var first = input.Days[0];

        var chips = new List<string>(4) { Capitalize(FashionAiTaxonomy.OccasionLabelVi(first.Occasion)) };
        if (!string.IsNullOrWhiteSpace(guidance.LabelVi) && guidance.StylePreset != "auto")
            chips.Add(guidance.LabelVi);
        if (first.Weather is { } w)
            chips.Add($"{Math.Round(w.TempMaxC):0}°C");

        var understood = WeeklyOutfitGuardrails.SanitizeUnderstoodChips(chips);
        var days = input.Days.Select(d =>
        {
            var presetLabel = guidance.StylePreset == "auto" ? "" : guidance.StylePreset.Replace('_', ' ');
            var query = $"clean {presetLabel} {d.Occasion} everyday outfit".Replace("  ", " ").Trim();
            return new ParsedDayIntent([], [], null, [], query, gender, new Dictionary<string, string>());
        }).ToArray();

        return new IntentParseOutput(understood, days);
    }

    public async Task<IntentParseOutput> ParseIntentAsync(IntentParseInput input, CancellationToken ct = default)
    {
        ct.ThrowIfCancellationRequested();
        var guidance = playbook.BuildPromptGuidance(input.StylePreset);

        var payload = JsonSerializer.Serialize(new
        {
            mode = input.Mode,
            stylePreset = guidance.StylePreset,
            stylePresetLabelVi = guidance.LabelVi,
            stylePresetSummary = guidance.Summary,
            defaultGenderPreference = string.IsNullOrWhiteSpace(input.GenderPreference) ? "any" : input.GenderPreference,
            preferredColors = input.PreferredColors,
            preferredStyleTags = input.PreferredStyleTags,
            destination = input.Destination,
            days = input.Days.Select(d => new
            {
                d.DayLabel,
                d.Occasion,
                occasionLabelVi = FashionAiTaxonomy.OccasionLabelVi(d.Occasion),
                note = string.IsNullOrWhiteSpace(d.Note) ? null : d.Note.Trim(),
                weather = d.Weather is null ? null : new
                {
                    d.Weather.TempMinC,
                    d.Weather.TempMaxC,
                    rainProb = d.Weather.PrecipitationProbability ?? 0,
                    uvMax = d.Weather.UvIndexMax ?? 5.0,
                    d.Weather.ConditionVi
                }
            }).ToArray()
        }, Json);

        var raw = await llm.CompleteJsonAsync(
            new LlmJsonRequest(
                SchemaName: "fashion_intent_parse",
                SystemPrompt: FashionStylistPrompts.IntentSystemPrompt,
                UserContent: payload,
                JsonSchema: FashionStylistPrompts.IntentSchema,
                MaxOutputTokens: 2048,
                MaxResponseBytes: 64 * 1024,
                ReasoningEffort: LlmReasoningEffort.Low,
                TaskRole: LlmTaskRole.Fast),
            ct);

        try
        {
            var parsed = JsonSerializer.Deserialize<IntentWire>(raw, Json);
            if (parsed?.Days is null || parsed.Days.Length != input.Days.Length)
                throw new JsonException("Day count mismatch in intent parse response.");

            var understood = WeeklyOutfitGuardrails.SanitizeUnderstoodChips(parsed.Understood ?? []);
            var defaultGender = input.GenderPreference is "men" or "women" ? input.GenderPreference : "any";
            var days = parsed.Days.Select((d, idx) => SanitizeDayIntent(d, input.Days[idx], guidance, defaultGender)).ToArray();
            return new IntentParseOutput(understood, days);
        }
        catch (Exception error) when (error is JsonException or InvalidOperationException)
        {
            throw new AiProviderException(502, "AI chưa phân tích được yêu cầu hợp lệ. Vui lòng thử lại.");
        }
    }

    public Task<FashionAiRecommendResponse> RecommendAsync(
        FashionAiDayPlan[] days,
        FashionAiPlanningGoal goal,
        IReadOnlyList<OutfitItem> wardrobe,
        StyleMemory? styleMemory,
        CancellationToken ct = default)
    {
        var today = DateOnly.FromDateTime(time.GetUtcNow().UtcDateTime);
        var likedIds = (styleMemory?.LikedOutfits ?? [])
            .SelectMany(ids => ids)
            .ToHashSet(StringComparer.Ordinal);
        var preferredColors = (styleMemory?.PreferredColors ?? [])
            .ToHashSet(StringComparer.OrdinalIgnoreCase);
        var avoidedIds = (styleMemory?.AvoidedItemIds ?? [])
            .ToHashSet(StringComparer.Ordinal);

        var mappedWardrobe = wardrobe
            .Where(item => item.Category is not ("unknown" or "accessory"))
            .Take(200)
            .Select(item => MapWardrobeItem(item, today, likedIds, preferredColors, avoidedIds))
            .ToArray();

        return fashionAi.RecommendAsync(
            new FashionAiRecommendRequest(days, goal, mappedWardrobe),
            ct);
    }

    public async Task<SelectionOutcome<SelectedOutfitResult>> SelectSingleOutfitsAsync(
        SingleSelectionRequest request,
        CancellationToken ct = default)
    {
        ct.ThrowIfCancellationRequested();
        if (request.Candidates.Length == 0)
            return new([]);

        var guidance = playbook.BuildPromptGuidance(request.StylePreset);
        var targetCount = Math.Min(3, request.Candidates.Length);
        var payload = JsonSerializer.Serialize(new
        {
            occasion = request.Occasion,
            occasionLabelVi = FashionAiTaxonomy.OccasionLabelVi(request.Occasion),
            preferences = string.IsNullOrWhiteSpace(request.Preferences) ? null : request.Preferences.Trim(),
            stylePreset = guidance.StylePreset,
            stylePresetLabelVi = guidance.LabelVi,
            weather = FormatWeatherWire(request.Weather),
            candidates = request.Candidates.Select((c, idx) => new
            {
                candidateIndex = idx,
                totalScore = c.Candidate.Scores.Total,
                items = FormatItemsWire(c.Items)
            }).ToArray()
        }, Json);

        try
        {
            var raw = await llm.CompleteJsonAsync(
                new LlmJsonRequest(
                    SchemaName: "fashion_select_single",
                    SystemPrompt: FashionStylistPrompts.SelectSingleSystemPrompt,
                    UserContent: payload,
                    JsonSchema: FashionStylistPrompts.SelectSingleSchema,
                    MaxOutputTokens: 2048,
                    MaxResponseBytes: 64 * 1024,
                    ReasoningEffort: LlmReasoningEffort.Low,
                    TaskRole: LlmTaskRole.Fast),
                ct);

            var parsed = JsonSerializer.Deserialize<SelectSingleWire>(raw, Json);
            if (parsed?.Selected is null || parsed.Selected.Length == 0)
                throw new JsonException("Empty selection returned.");

            var results = new List<SelectedOutfitResult>(targetCount);
            var usedIndices = new HashSet<int>();
            foreach (var entry in parsed.Selected)
            {
                if (results.Count >= targetCount) break;
                if (entry.CandidateIndex < 0 || entry.CandidateIndex >= request.Candidates.Length)
                    continue;
                if (!usedIndices.Add(entry.CandidateIndex))
                    continue;

                var picked = request.Candidates[entry.CandidateIndex];
                results.Add(BuildSanitizedResult(
                    picked.Candidate.ItemIds,
                    picked.Items,
                    entry.Explanation,
                    entry.StyleBadges,
                    request.Occasion,
                    guidance,
                    request.Weather));
            }

            if (results.Count == 0)
                throw new JsonException("No valid candidateIndex in response.");

            // Top up to targetCount if LLM returned fewer distinct valid indices than requested
            for (var i = 0; i < request.Candidates.Length && results.Count < targetCount; i++)
            {
                if (!usedIndices.Add(i)) continue;
                var picked = request.Candidates[i];
                results.Add(BuildGroundedResult(picked.Candidate.ItemIds, picked.Items, request.Occasion, guidance, request.Weather));
            }

            return new([.. results]);
        }
        catch (OperationCanceledException) when (ct.IsCancellationRequested)
        {
            throw;
        }
        catch (Exception ex) when (IsRecoverableSelectionFailure(ex))
        {
            var fallback = request.Candidates
                .Take(targetCount)
                .Select(c => BuildGroundedResult(c.Candidate.ItemIds, c.Items, request.Occasion, guidance, request.Weather))
                .ToArray();
            return new(fallback, "AI diễn giải đang bận; hệ thống tạm hiển thị gợi ý điểm cao nhất từ lõi phối đồ.");
        }
    }

    public async Task<SelectionOutcome<SelectedOutfitResult>> SelectMultiDayOutfitsAsync(
        MultiDaySelectionRequest request,
        CancellationToken ct = default)
    {
        ct.ThrowIfCancellationRequested();
        if (request.Days.Length == 0)
            return new([]);

        var guidance = playbook.BuildPromptGuidance(request.StylePreset);
        var payload = JsonSerializer.Serialize(new
        {
            mode = request.Mode,
            stylePreset = guidance.StylePreset,
            stylePresetLabelVi = guidance.LabelVi,
            destinationName = request.DestinationName,
            destinationSummary = request.DestinationSummary,
            alreadyPackedItemNames = request.AlreadyPackedItemNames,
            adjacentItemNames = request.AdjacentItemNames,
            days = request.Days.Select(d => new
            {
                dayIndex = d.DayIndex,
                d.DayLabel,
                d.Occasion,
                occasionLabelVi = FashionAiTaxonomy.OccasionLabelVi(d.Occasion),
                note = string.IsNullOrWhiteSpace(d.Note) ? null : d.Note.Trim(),
                weather = FormatWeatherWire(d.Weather),
                candidates = d.Candidates.Select((c, idx) => new
                {
                    candidateIndex = idx,
                    totalScore = c.Candidate.Scores.Total,
                    items = FormatItemsWire(c.Items)
                }).ToArray()
            }).ToArray()
        }, Json);

        try
        {
            var raw = await llm.CompleteJsonAsync(
                new LlmJsonRequest(
                    SchemaName: "fashion_select_multiday",
                    SystemPrompt: FashionStylistPrompts.SelectMultiDaySystemPrompt,
                    UserContent: payload,
                    JsonSchema: FashionStylistPrompts.SelectMultiDaySchema,
                    MaxOutputTokens: 3072,
                    MaxResponseBytes: 96 * 1024,
                    ReasoningEffort: LlmReasoningEffort.Low,
                    TaskRole: LlmTaskRole.Fast),
                ct);

            var parsed = JsonSerializer.Deserialize<SelectMultiDayWire>(raw, Json);
            if (parsed?.Days is null || parsed.Days.Length == 0)
                throw new JsonException("Empty multiday selection.");

            var byDayIndex = new Dictionary<int, SelectMultiDayItemWire>();
            foreach (var item in parsed.Days)
                byDayIndex.TryAdd(item.DayIndex, item);

            var results = new SelectedOutfitResult[request.Days.Length];
            for (var i = 0; i < request.Days.Length; i++)
            {
                var dayInput = request.Days[i];
                if (dayInput.Candidates.Length == 0)
                    throw new AiProviderException(502, "Lõi AI trả danh sách bộ phối rỗng.");

                if (byDayIndex.TryGetValue(dayInput.DayIndex, out var chosenWire) &&
                    chosenWire.CandidateIndex >= 0 &&
                    chosenWire.CandidateIndex < dayInput.Candidates.Length)
                {
                    var picked = dayInput.Candidates[chosenWire.CandidateIndex];
                    results[i] = BuildSanitizedResult(
                        picked.Candidate.ItemIds,
                        picked.Items,
                        chosenWire.Explanation,
                        chosenWire.StyleBadges,
                        dayInput.Occasion,
                        guidance,
                        dayInput.Weather);
                }
                else
                {
                    var fallbackCand = dayInput.Candidates[0];
                    results[i] = BuildGroundedResult(
                        fallbackCand.Candidate.ItemIds,
                        fallbackCand.Items,
                        dayInput.Occasion,
                        guidance,
                        dayInput.Weather);
                }
            }

            return new(results);
        }
        catch (OperationCanceledException) when (ct.IsCancellationRequested)
        {
            throw;
        }
        catch (Exception ex) when (IsRecoverableSelectionFailure(ex))
        {
            var fallback = request.Days.Select(d =>
            {
                var top = d.Candidates[0];
                return BuildGroundedResult(top.Candidate.ItemIds, top.Items, d.Occasion, guidance, d.Weather);
            }).ToArray();
            return new(fallback, "AI diễn giải đang bận; hệ thống tạm hiển thị lịch phối điểm cao nhất từ lõi phối đồ.");
        }
    }

    public static OutfitItem[] EnsureKnownItemIds(string[] itemIds, Dictionary<string, OutfitItem> itemById)
    {
        if (itemIds is null || itemIds.Length == 0)
            throw new AiProviderException(502, "Lõi AI trả bộ phối rỗng. Vui lòng thử lại.");

        var resolved = new OutfitItem[itemIds.Length];
        for (var i = 0; i < itemIds.Length; i++)
        {
            if (string.IsNullOrWhiteSpace(itemIds[i]) || !itemById.TryGetValue(itemIds[i], out var item))
                throw new AiProviderException(502, "Lõi AI trả mã món không tồn tại trong tủ đồ. Vui lòng thử lại.");
            resolved[i] = item;
        }
        return resolved;
    }

    public static FashionAiWeather ToFashionWeather(DailyWeatherSummary? weather) =>
        weather is null
            ? new FashionAiWeather()
            : new FashionAiWeather(
                TempMinC: weather.TempMinC,
                TempMaxC: weather.TempMaxC,
                RainProb: Math.Clamp(weather.PrecipitationProbability ?? 0, 0, 100),
                UvMax: Math.Clamp(weather.UvIndexMax ?? 5.0, 0.0, 16.0));

    public static MissingItemAlert[] MapMissingAlerts(FashionAiMissingItemCir[]? items) =>
        items is { Length: > 0 }
            ? items.Select(m => new MissingItemAlert(m.TargetCategory, m.Reason, m.SuggestedQueryEn)).ToArray()
            : [];

    public static string? CombineNotices(string? primaryNotice, string? softRelaxNote, string[]? conflictNotes)
    {
        var parts = new List<string>(4);
        if (!string.IsNullOrWhiteSpace(primaryNotice))
            parts.Add(primaryNotice.Trim());
        if (!string.IsNullOrWhiteSpace(softRelaxNote))
            parts.Add(softRelaxNote.Trim());
        if (conflictNotes is { Length: > 0 })
        {
            foreach (var note in conflictNotes)
            {
                if (!string.IsNullOrWhiteSpace(note))
                    parts.Add(note.Trim());
            }
        }
        return parts.Count == 0 ? null : string.Join(" ", parts.Distinct(StringComparer.Ordinal));
    }

    private static bool IsRecoverableSelectionFailure(Exception ex) =>
        ex is JsonException or InvalidOperationException ||
        (ex is AiProviderException ai && (ai.IsTransient || ai.StatusCode is 429 or 502 or 504));

    private static SelectedOutfitResult BuildSanitizedResult(
        string[] itemIds,
        OutfitItem[] items,
        string? rawExplanation,
        string[]? rawBadges,
        string occasion,
        PlaybookPromptGuidance guidance,
        DailyWeatherSummary? weather)
    {
        var explanation = WeeklyOutfitGuardrails.SanitizeExplanation(rawExplanation, items, occasion, guidance, weather);
        var badges = WeeklyOutfitGuardrails.FilterGroundedStyleBadges(
            (rawBadges ?? [])
                .Where(b => !string.IsNullOrWhiteSpace(b))
                .Select(b => b.Trim())
                .Where(b => b.Length <= 40)
                .Distinct(StringComparer.OrdinalIgnoreCase)
                .ToArray(),
            items,
            weather);
        return new(itemIds, explanation, badges);
    }

    private static SelectedOutfitResult BuildGroundedResult(
        string[] itemIds,
        OutfitItem[] items,
        string occasion,
        PlaybookPromptGuidance guidance,
        DailyWeatherSummary? weather) =>
        BuildSanitizedResult(itemIds, items, null, null, occasion, guidance, weather);

    private static object? FormatWeatherWire(DailyWeatherSummary? weather) =>
        weather is null
            ? null
            : new
            {
                weather.TempMinC,
                weather.TempMaxC,
                rainProb = weather.PrecipitationProbability,
                weather.ConditionCode,
                weather.ConditionVi
            };

    private static object[] FormatItemsWire(OutfitItem[] items) =>
        items.Select(i => (object)new
        {
            i.Name,
            i.Category,
            i.Subcategory,
            i.Colors,
            i.Pattern,
            i.Fit,
            i.Formality,
            i.WeatherWeight,
            i.Details
        }).ToArray();

    private static ParsedDayIntent SanitizeDayIntent(
        IntentDayWire wire,
        IntentDaySpec spec,
        PlaybookPromptGuidance guidance,
        string defaultGender)
    {
        var hardRules = (wire.HardRules ?? [])
            .Select(r => new FashionAiRule(
                Mode: r.Mode?.Trim().ToLowerInvariant() ?? "",
                Category: r.Category?.Trim().ToLowerInvariant() ?? "all",
                Field: r.Field?.Trim() ?? "",
                Value: r.Value?.Trim().ToLowerInvariant() ?? ""))
            .Where(r => r.Mode is "require" or "exclude" &&
                        FashionAiTaxonomy.RuleCategories.Contains(r.Category) &&
                        FashionAiTaxonomy.IsValidRuleValue(r.Field, r.Value))
            .Distinct()
            .Take(30)
            .ToArray();

        var dressCodeColors = (wire.DressCodeColors ?? [])
            .Select(c => c.Trim().ToLowerInvariant())
            .Where(c => FashionAiTaxonomy.ColorCodes.Contains(c))
            .Distinct(StringComparer.Ordinal)
            .Take(6)
            .ToArray();

        var softPrefs = (wire.SoftPreferences ?? [])
            .Select(p => new FashionAiSoftPreference(
                Direction: p.Direction?.Trim().ToLowerInvariant() ?? "",
                Field: p.Field?.Trim() ?? "",
                Value: p.Value?.Trim().ToLowerInvariant() ?? "",
                Weight: Math.Clamp(p.Weight ?? 0.06, 0.01, 0.15)))
            .Where(p => p.Direction is "prefer" or "avoid" &&
                        FashionAiTaxonomy.SoftFields.Contains(p.Field) &&
                        FashionAiTaxonomy.IsValidRuleValue(p.Field, p.Value))
            .Take(20)
            .ToArray();

        var styleQuery = string.IsNullOrWhiteSpace(wire.StyleQueryEn)
            ? $"clean balanced {spec.Occasion} {guidance.StylePreset} outfit"
            : wire.StyleQueryEn.Trim();
        if (styleQuery.Length > 400)
            styleQuery = styleQuery[..400].TrimEnd();

        var slotQueries = new Dictionary<string, string>(StringComparer.Ordinal);
        if (wire.SlotQueriesEn is not null)
        {
            TryAddSlot(slotQueries, "top", wire.SlotQueriesEn.Top);
            TryAddSlot(slotQueries, "bottom", wire.SlotQueriesEn.Bottom);
            TryAddSlot(slotQueries, "dress", wire.SlotQueriesEn.Dress);
            TryAddSlot(slotQueries, "shoes", wire.SlotQueriesEn.Shoes);
            TryAddSlot(slotQueries, "outerwear", wire.SlotQueriesEn.Outerwear);
        }

        var gender = wire.GenderPreference?.Trim().ToLowerInvariant() is "men" or "women" or "any"
            ? wire.GenderPreference.Trim().ToLowerInvariant()
            : defaultGender;

        var dressCodeName = string.IsNullOrWhiteSpace(wire.DressCodeName)
            ? null
            : wire.DressCodeName.Trim();
        if (dressCodeName is { Length: > 80 })
            dressCodeName = dressCodeName[..80].TrimEnd();

        return new ParsedDayIntent(hardRules, dressCodeColors, dressCodeName, softPrefs, styleQuery, gender, slotQueries);
    }

    private static void TryAddSlot(Dictionary<string, string> map, string key, string? value)
    {
        if (string.IsNullOrWhiteSpace(value)) return;
        var clean = value.Trim();
        map[key] = clean.Length <= 200 ? clean : clean[..200].TrimEnd();
    }

    private static FashionAiWardrobeItem MapWardrobeItem(
        OutfitItem item,
        DateOnly today,
        HashSet<string> likedIds,
        HashSet<string> preferredColors,
        HashSet<string> avoidedIds)
    {
        var lastWornDays = item.LastWornAt is { } lw
            ? Math.Max(0, today.DayNumber - DateOnly.FromDateTime(lw.UtcDateTime).DayNumber)
            : (item.WearCount == 0 ? 20 : 7);

        var score = 0.0;
        if (likedIds.Contains(item.ItemId)) score += 0.45;
        if (item.IsFavorite == true) score += 0.25;
        if (item.Colors.Any(preferredColors.Contains)) score += 0.15;
        if (avoidedIds.Contains(item.ItemId)) score -= 0.85;
        score = Math.Clamp(score, -1.0, 1.0);

        var lifeTags = (item.LifeTags ?? [])
            .Where(FashionAiTaxonomy.LifeTagSet.Contains)
            .Distinct(StringComparer.Ordinal)
            .Take(22)
            .ToArray();

        var occasions = (item.Occasions ?? [])
            .Where(FashionAiTaxonomy.OccasionSet.Contains)
            .Distinct(StringComparer.Ordinal)
            .Take(7)
            .ToArray();

        return new FashionAiWardrobeItem(
            Id: item.ItemId,
            Name: item.Name,
            Cat: item.Category,
            Colors: item.Colors.ToArray(),
            Pattern: item.Pattern,
            Fit: item.Fit,
            Formality: item.Formality ?? "casual",
            WeatherWeight: item.WeatherWeight ?? "medium",
            LifeTags: lifeTags,
            LastWornDays: lastWornDays,
            StyleMemoryScore: Math.Round(score, 2),
            EmbeddingInt8Base64: item.EmbeddingInt8Base64,
            Scale: item.Scale,
            EnLabel: item.EnLabel,
            Occasions: occasions.Length > 0 ? occasions : null);
    }

    private static string Capitalize(string s) =>
        string.IsNullOrEmpty(s) ? s : char.ToUpperInvariant(s[0]) + s[1..];
}
