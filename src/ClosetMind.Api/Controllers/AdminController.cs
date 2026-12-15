using ClosetMind.Api.Security;
using ClosetMind.Application.Abstractions;
using ClosetMind.Application.Exceptions;
using ClosetMind.Application.Models;
using ClosetMind.Application.Options;
using ClosetMind.Application.Services;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.RateLimiting;
using Microsoft.Extensions.Options;

namespace ClosetMind.Api.Controllers;

[ApiController]
[Route("api/admin")]
[EnableRateLimiting("admin-read")]
public sealed class AdminController(
    IOptions<AuthOptions> authOptions,
    IOptions<AdminOptions> adminOptions,
    IOptions<RateLimitOptions> rateLimitOptions,
    IOptions<LlmOptions> llmOptions,
    IOptions<RecognitionOptions> recognitionOptions,
    IOptions<TryOnOptions> tryOnOptions,
    IOptions<CloudinaryOptions> cloudinaryOptions,
    IEnumerable<ILlmChatProvider> llmProviders,
    IEnumerable<IGarmentVisionProvider> visionProviders,
    IEnumerable<ITryOnProvider> tryOnProviders,
    IOmniTryProvider omniTryProvider,
    IFashionAiClient fashionAiClient,
    UsageQuotaGuard quota,
    SystemTelemetryTracker telemetry,
    TimeProvider time,
    IHostEnvironment environment) : ControllerBase
{

    [HttpGet("overview")]
    public ActionResult<AdminOverviewResponse> GetOverview()
    {
        if (!authOptions.Value.Enabled || !UserIdentity.IsAdmin(User, adminOptions.Value))
            throw new AiProviderException(403, "Bạn không có quyền truy cập bảng điều khiển quản trị.");

        Response.Headers.CacheControl = "no-store";

        var now = time.GetUtcNow();
        var telemetrySnapshot = telemetry.GetSnapshot();
        var quotaSnapshot = quota.GetDailySnapshot();
        var rateLimits = rateLimitOptions.Value;

        var providers = BuildProviderStatuses(telemetrySnapshot);
        var uptimeSeconds = Math.Max(0, (long)(now - telemetrySnapshot.StartedAtUtc).TotalSeconds);

        return Ok(new AdminOverviewResponse(
            Scope: "instance",
            GeneratedAtUtc: now,
            StartedAtUtc: telemetrySnapshot.StartedAtUtc,
            UptimeSeconds: uptimeSeconds,
            Environment: environment.EnvironmentName,
            AuthEnabled: authOptions.Value.Enabled,
            DailyQuota: quotaSnapshot,
            RateLimits: new AdminRateLimitSnapshot(
                StandardPerMinute: rateLimits.StandardPerMinute,
                TryOnPerMinute: rateLimits.TryOnPerMinute,
                AdminPerMinute: rateLimits.AdminPerMinute,
                RateLimitRejectedToday: telemetrySnapshot.RateLimitRejectedToday),
            Capabilities: telemetrySnapshot.Capabilities,
            Providers: providers,
            HourlyUtc: telemetrySnapshot.HourlyUtc));
    }

    private List<AdminProviderStatus> BuildProviderStatuses(TelemetrySnapshot snapshot)
    {
        var list = new List<AdminProviderStatus>();

        var llmByName = llmProviders.ToDictionary(p => p.Name, StringComparer.OrdinalIgnoreCase);
        var llmOrder = llmOptions.Value.ProviderOrder.Distinct(StringComparer.OrdinalIgnoreCase).ToArray();
        for (var i = 0; i < llmOrder.Length; i++)
        {
            var name = llmOrder[i];
            var configured = llmByName.TryGetValue(name, out var provider) && provider.IsConfigured;
            list.Add(CreateStatus("llm", name, configured, priority: i + 1, snapshot.Providers));
        }

        var visionByName = visionProviders.ToDictionary(p => p.Name, StringComparer.OrdinalIgnoreCase);
        var visionOrder = recognitionOptions.Value.ProviderOrder.Distinct(StringComparer.OrdinalIgnoreCase).ToArray();
        for (var i = 0; i < visionOrder.Length; i++)
        {
            var name = visionOrder[i];
            var configured = visionByName.TryGetValue(name, out var provider) && provider.IsConfigured;
            list.Add(CreateStatus("vision", name, configured, priority: i + 1, snapshot.Providers));
        }

        var tryOnByName = tryOnProviders.ToDictionary(p => p.Name, StringComparer.OrdinalIgnoreCase);
        var tryOnOrder = tryOnOptions.Value.ProviderOrder.Distinct(StringComparer.OrdinalIgnoreCase).ToArray();
        for (var i = 0; i < tryOnOrder.Length; i++)
        {
            var name = tryOnOrder[i];
            var configured = tryOnByName.TryGetValue(name, out var provider) && provider.IsConfigured;
            list.Add(CreateStatus("tryOn", name, configured, priority: i + 1, snapshot.Providers));
        }

        list.Add(CreateStatus("tryOn", "omnitry", omniTryProvider.IsConfigured, priority: null, snapshot.Providers));
        list.Add(CreateStatus("weather", "open-meteo", isConfigured: true, priority: 1, snapshot.Providers));
        list.Add(CreateStatus("weather", "met-no", isConfigured: true, priority: 2, snapshot.Providers));

        var geminiSearchConfigured = llmByName.TryGetValue("gemini", out var geminiProvider) && geminiProvider.IsConfigured;
        list.Add(CreateStatus("search", "gemini-grounding", geminiSearchConfigured, priority: 1, snapshot.Providers));
        list.Add(CreateStatus("search", "open-meteo-geo", isConfigured: true, priority: 2, snapshot.Providers));

        var cloudinary = cloudinaryOptions.Value;
        var cloudinaryConfigured = !string.IsNullOrWhiteSpace(cloudinary.CloudName) &&
                                   !string.IsNullOrWhiteSpace(cloudinary.ApiKey) &&
                                   !string.IsNullOrWhiteSpace(cloudinary.ApiSecret);
        list.Add(CreateStatus("media", "cloudinary", cloudinaryConfigured, priority: 1, snapshot.Providers));
        list.Add(CreateStatus("fashionAi", "fashion-core", fashionAiClient.IsConfigured, priority: 1, snapshot.Providers));

        return list;
    }

    private static AdminProviderStatus CreateStatus(
        string group,
        string name,
        bool isConfigured,
        int? priority,
        IReadOnlyDictionary<string, ProviderTelemetryStats> providers)
    {
        var key = $"{group}:{name.ToLowerInvariant()}";
        providers.TryGetValue(key, out var stats);

        var status = !isConfigured
            ? "unconfigured"
            : stats is null || (stats.SuccessCount == 0 && stats.FailureCount == 0)
                ? "ready"
                : stats.LastFailureAtUtc is not null &&
                  (stats.LastSuccessAtUtc is null || stats.LastFailureAtUtc >= stats.LastSuccessAtUtc)
                    ? "degraded"
                    : "healthy";

        return new AdminProviderStatus(
            Group: group,
            Name: name,
            IsConfigured: isConfigured,
            Priority: priority,
            Status: status,
            SuccessCount: stats?.SuccessCount ?? 0,
            FailureCount: stats?.FailureCount ?? 0,
            AvgLatencyMs: stats?.AvgLatencyMs ?? 0,
            P95LatencyMs: stats?.P95LatencyMs ?? 0,
            LastSuccessAtUtc: stats?.LastSuccessAtUtc,
            LastFailureAtUtc: stats?.LastFailureAtUtc,
            LastFailureCode: stats?.LastFailureCode);
    }
}
