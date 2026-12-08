using System.Diagnostics;
using ClosetMind.Application.Abstractions;
using ClosetMind.Application.Exceptions;
using ClosetMind.Application.Options;
using ClosetMind.Application.Services;
using Microsoft.Extensions.Options;

namespace ClosetMind.Infrastructure.Llm;

public sealed class FallbackLlmChatOrchestrator(
    IEnumerable<ILlmChatProvider> providers,
    IOptions<LlmOptions> options,
    SystemTelemetryTracker telemetry) : ILlmChatOrchestrator
{
    public async Task<string> CompleteJsonAsync(LlmJsonRequest request, CancellationToken ct)
    {
        ct.ThrowIfCancellationRequested();
        var settings = options.Value;
        var byName = providers.ToDictionary(p => p.Name, StringComparer.OrdinalIgnoreCase);
        var orderSource = request.TaskRole == LlmTaskRole.Critique && settings.CritiqueProviderOrder.Length > 0
            ? settings.CritiqueProviderOrder
            : settings.ProviderOrder;
        var ordered = orderSource
            .Where(name => byName.TryGetValue(name, out var p) && p.IsConfigured)
            .Select(name => byName[name])
            .Distinct()
            .ToList();

        if (ordered.Count == 0)
            throw new AiProviderException(503, "Chưa cấu hình khóa AI (Groq/Gemini) trên API.");

        using var overallDeadline = CancellationTokenSource.CreateLinkedTokenSource(ct);
        overallDeadline.CancelAfter(TimeSpan.FromSeconds(settings.TimeoutSeconds));
        var totalStart = Stopwatch.GetTimestamp();

        for (var i = 0; i < ordered.Count; i++)
        {
            var provider = ordered[i];
            var hasNext = i < ordered.Count - 1;
            var elapsedSeconds = Stopwatch.GetElapsedTime(totalStart).TotalSeconds;
            var remainingSeconds = Math.Max(0.5, settings.TimeoutSeconds - elapsedSeconds);
            var budgetSeconds = hasNext && remainingSeconds > 3.0
                ? Math.Min(provider.TimeoutSeconds, Math.Max(2.0, Math.Floor(remainingSeconds * 0.55)))
                : Math.Min(provider.TimeoutSeconds, remainingSeconds);

            using var providerDeadline = CancellationTokenSource.CreateLinkedTokenSource(overallDeadline.Token);
            providerDeadline.CancelAfter(TimeSpan.FromSeconds(budgetSeconds));
            var attemptStart = Stopwatch.GetTimestamp();

            try
            {
                var result = await provider.CompleteJsonAsync(request, providerDeadline.Token);
                telemetry.RecordProviderAttempt($"llm:{provider.Name}", true, Stopwatch.GetElapsedTime(attemptStart).TotalMilliseconds);
                telemetry.RecordCapabilityOutcome("llm", true, Stopwatch.GetElapsedTime(totalStart).TotalMilliseconds, usedFallback: i > 0);
                return result;
            }
            catch (Exception error)
            {
                if (!ct.IsCancellationRequested)
                {
                    telemetry.RecordProviderAttempt(
                        $"llm:{provider.Name}",
                        false,
                        Stopwatch.GetElapsedTime(attemptStart).TotalMilliseconds,
                        SystemTelemetryTracker.ExtractSafeStatusCode(error));
                }

                if (hasNext &&
                    !ct.IsCancellationRequested &&
                    !overallDeadline.IsCancellationRequested &&
                    IsTransient(error))
                {
                    continue;
                }

                if (!ct.IsCancellationRequested)
                {
                    telemetry.RecordCapabilityOutcome("llm", false, Stopwatch.GetElapsedTime(totalStart).TotalMilliseconds, usedFallback: i > 0);
                }
                throw;
            }
        }

        if (!ct.IsCancellationRequested)
            telemetry.RecordCapabilityOutcome("llm", false, Stopwatch.GetElapsedTime(totalStart).TotalMilliseconds, usedFallback: ordered.Count > 1);
        throw new AiProviderException(503, "Dịch vụ AI chưa sẵn sàng. Vui lòng thử lại sau.");
    }

    private static bool IsTransient(Exception error) => error switch
    {
        AiProviderException provider => provider.IsTransient,
        HttpRequestException => true,
        IOException => true,
        OperationCanceledException => true,
        _ => false
    };
}
