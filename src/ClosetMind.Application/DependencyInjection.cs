using ClosetMind.Application.Services;
using Microsoft.Extensions.DependencyInjection;

namespace ClosetMind.Application;

public static class DependencyInjection
{
    public static IServiceCollection AddClosetMindApplication(
        this IServiceCollection services,
        params string[] playbookCandidatePaths)
    {
        services.AddSingleton(_ => new FashionPlaybookStore(playbookCandidatePaths));
        services.AddSingleton<SystemTelemetryTracker>();
        services.AddSingleton<UsageQuotaGuard>();
        services.AddSingleton<TryOnConcurrencyGate>();
        services.AddTransient<GarmentEmbedService>();
        services.AddTransient<FashionStylistPipeline>();
        services.AddTransient<OutfitSuggestionService>();
        services.AddTransient<WeeklyOutfitService>();
        services.AddTransient<StylistAgentTools>();
        services.AddTransient<StylistAgentService>();
        services.AddTransient<GarmentRecognitionService>();
        services.AddTransient<TryOnService>();
        services.AddTransient<OutfitTryOnOrchestrator>();
        return services;
    }
}
