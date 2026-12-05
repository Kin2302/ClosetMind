using ClosetMind.Application.Abstractions;
using ClosetMind.Application.Exceptions;
using ClosetMind.Application.Options;
using Microsoft.Extensions.Options;

namespace ClosetMind.Infrastructure.Llm;

public sealed class FallbackLlmChatOrchestrator(
    IEnumerable<ILlmChatProvider> providers,
    IOptions<LlmOptions> options) : ILlmChatOrchestrator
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

        for (var i = 0; i < ordered.Count; i++)
        {
            var provider = ordered[i];
            var hasNext = i < ordered.Count - 1;
            using var providerDeadline = CancellationTokenSource.CreateLinkedTokenSource(overallDeadline.Token);
            providerDeadline.CancelAfter(TimeSpan.FromSeconds(provider.TimeoutSeconds));

            try
            {
                return await provider.CompleteJsonAsync(request, providerDeadline.Token);
            }
            catch (Exception error) when (hasNext &&
                                          !ct.IsCancellationRequested &&
                                          !overallDeadline.IsCancellationRequested &&
                                          IsTransient(error))
            {
                continue;
            }
        }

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
