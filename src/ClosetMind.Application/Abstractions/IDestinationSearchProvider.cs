using ClosetMind.Application.Models;

namespace ClosetMind.Application.Abstractions;

public sealed record DestinationSearchOutcome(
    DestinationInsight Insight,
    bool CacheHit,
    bool UsedFallback,
    int LatencyMs);

public interface IDestinationSearchProvider
{
    Task<DestinationSearchOutcome> SearchAsync(
        string destination,
        WeeklyLocation? providedLocation,
        string[] concepts,
        string? userNeeds,
        CancellationToken ct,
        DateOnly? tripStartDate = null,
        DateOnly? tripEndDate = null);
}
