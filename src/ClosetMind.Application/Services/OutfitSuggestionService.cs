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

        var today = DateOnly.FromDateTime(time.GetUtcNow().UtcDateTime);
        DailyWeatherSummary? todayWeather = null;
        if (request.Location is not null)
        {
            var weatherResult = await weather.GetDailyForecastAsync(request.Location, ct);
            weatherResult.ByDate.TryGetValue(today, out todayWeather);
        }

        var intent = await pipeline.ParseIntentAsync(
            new IntentParseInput(
                Mode: "single_top3",
                StylePreset: request.StylePreset,
                GenderPreference: request.StyleMemory?.GenderPreference,
                PreferredColors: request.StyleMemory?.PreferredColors?.ToArray() ?? [],
                PreferredStyleTags: request.StyleMemory?.PreferredStyleTags?.ToArray() ?? [],
                Destination: null,
                Days: [new IntentDaySpec("Hôm nay", request.Occasion, request.Preferences, todayWeather)]),
            ct);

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
            GenderPreference: dayIntent.GenderPreference);

        var goal = new FashionAiPlanningGoal(
            Mode: "single_top3",
            PackMode: "minimal",
            ExcludedOutfits: request.ExcludedOutfits);

        var rec = await pipeline.RecommendAsync([dayPlan], goal, items, request.StyleMemory, ct);
        var notice = FashionStylistPipeline.CombineNotices(rec.Notice, rec.SoftRelaxNote, rec.ConflictNotes);
        var missing = FashionStylistPipeline.MapMissingAlerts(rec.MissingItemsCIR);

        if (rec.Outfits.Length == 0)
            return new([], rec.Status, notice, intent.Understood, missing);

        var itemById = items.ToDictionary(i => i.ItemId, StringComparer.Ordinal);
        var batchInputs = rec.Outfits
            .Select(o => new ExplanationOutfitInput(
                request.Occasion,
                todayWeather,
                FashionStylistPipeline.EnsureKnownItemIds(o.ItemIds, itemById)))
            .ToArray();

        var copies = await pipeline.WriteExplanationsAsync(
            new ExplanationBatchInput(request.StylePreset, null, batchInputs),
            ct);

        var outfits = rec.Outfits
            .Select((o, idx) => new OutfitSuggestion(o.ItemIds, copies[idx].Explanation, copies[idx].StyleBadges))
            .ToArray();

        return new(outfits, rec.Status, notice, intent.Understood, missing);
    }
}
