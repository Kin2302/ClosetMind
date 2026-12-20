using ClosetMind.Application.Abstractions;
using ClosetMind.Application.Exceptions;
using ClosetMind.Application.Models;

namespace ClosetMind.Application.Services;

public sealed class OutfitSuggestionService(
    FashionStylistPipeline pipeline,
    IWeatherProvider weather,
    TimeProvider time)
{
    public async Task<OutfitSuggestionResponse> SuggestAsync(OutfitSuggestionRequest request, CancellationToken ct, string? uid = null)
    {
        ct.ThrowIfCancellationRequested();

        if (request.ExcludedOutfits.Count >= 30)
            return new([], "session_limit_reached", null, [], []);

        var items = request.Items
            .Where(item => item.Category is not ("unknown" or "accessory"))
            .ToArray();

        if (!OutfitValidation.CanMakeOutfit(items))
            throw new AiProviderException(422, "Tủ chưa đủ nhóm: cần Áo + Quần/Chân váy hoặc Váy liền.");

        if (!OutfitValidation.CanSatisfyAnchors(items, request.AnchorItemIds, out var anchorError))
            throw new AiProviderException(422, anchorError!);

        DailyWeatherSummary? todayWeather = null;
        if (request.Location is not null)
        {
            var weatherResult = await weather.GetDailyForecastAsync(request.Location, ct);
            todayWeather = ResolveTodayWeather(weatherResult.ByDate, time.GetUtcNow());
        }

        var intentInput = new IntentParseInput(
            Mode: "single_top3",
            StylePreset: request.StylePreset,
            GenderPreference: request.StyleMemory?.GenderPreference,
            PreferredColors: request.StyleMemory?.PreferredColors?.ToArray() ?? [],
            PreferredStyleTags: request.StyleMemory?.PreferredStyleTags?.ToArray() ?? [],
            Destination: null,
            Days: [new IntentDaySpec("Hôm nay", request.Occasion, request.Preferences, todayWeather)]);

        var intent = string.IsNullOrWhiteSpace(request.Preferences)
            ? pipeline.BuildFastDayIntent(intentInput)
            : await pipeline.ParseIntentAsync(intentInput, ct);

        var dayIntent = intent.Days[0];
        var dayPlan = new FashionAiDayPlan(
            DayLabel: "Hôm nay",
            Occasion: request.Occasion,
            Weather: FashionStylistPipeline.ToFashionWeather(todayWeather),
            HardRules: dayIntent.HardRules,
            DressCodeColors: dayIntent.DressCodeColors,
            DressCodeName: dayIntent.DressCodeName,
            SoftPreferences: dayIntent.SoftPreferences,
            StyleQueryEn: dayIntent.StyleQueryEn,
            PinnedItemIds: request.AnchorItemIds ?? [],
            GenderPreference: dayIntent.GenderPreference,
            StylePreset: request.StylePreset,
            SlotQueriesEn: dayIntent.SlotQueriesEn);

        var goal = new FashionAiPlanningGoal(
            Mode: "single_top3",
            PackMode: "minimal",
            ExcludedOutfits: request.ExcludedOutfits,
            CandidatePoolSize: 12);

        var rec = await pipeline.RecommendAsync([dayPlan], goal, items, request.StyleMemory, ct);
        var notice = FashionStylistPipeline.CombineNotices(rec.Notice, rec.SoftRelaxNote, rec.ConflictNotes);
        var missing = FashionStylistPipeline.MapMissingAlerts(rec.MissingItemsCIR);

        if (rec.Outfits.Length == 0)
            return new([], rec.Status, notice, intent.Understood, missing);

        var itemById = items.ToDictionary(i => i.ItemId, StringComparer.Ordinal);
        var candidates = rec.Outfits
            .Select(o => new SelectionCandidateInput(
                o,
                FashionStylistPipeline.EnsureKnownItemIds(o.ItemIds, itemById)))
            .ToArray();

        var selection = await pipeline.SelectSingleOutfitsAsync(
            new SingleSelectionRequest(
                request.Occasion,
                request.Preferences,
                request.StylePreset,
                todayWeather,
                candidates),
            ct);

        var outfits = selection.Results
            .Select(r => new OutfitSuggestion(r.ItemIds, r.Explanation, r.StyleBadges))
            .ToArray();
        notice = FashionStylistPipeline.CombineNotices(notice, selection.FallbackNotice, null);

        return new(outfits, rec.Status, notice, intent.Understood, missing);
    }

    public static DailyWeatherSummary? ResolveTodayWeather(
        IReadOnlyDictionary<DateOnly, DailyWeatherSummary> byDate,
        DateTimeOffset utcNow)
    {
        if (byDate.Count == 0)
            return null;

        // Open-Meteo returns daily buckets in local timezone (Asia/Ho_Chi_Minh = UTC+7).
        var todayVn = DateOnly.FromDateTime(utcNow.UtcDateTime.AddHours(7));
        if (byDate.TryGetValue(todayVn, out var vnWeather))
            return vnWeather;

        var todayUtc = DateOnly.FromDateTime(utcNow.UtcDateTime);
        if (byDate.TryGetValue(todayUtc, out var utcWeather))
            return utcWeather;

        return byDate.OrderBy(kv => kv.Key).First().Value;
    }
}
