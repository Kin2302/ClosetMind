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
        var ordered = settings.ProviderOrder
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
            using var providerDeadline = CancellationTokenSource.CreateLinkedTokenSource(overallDeadline.Token);
            providerDeadline.CancelAfter(TimeSpan.FromSeconds(provider.TimeoutSeconds));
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
