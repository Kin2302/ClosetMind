using ClosetMind.Application.Models;

namespace ClosetMind.Application.Abstractions;

public interface IFashionAiClient
{
    bool IsConfigured { get; }

    Task<FashionAiEmbedResponse> EmbedGarmentAsync(FashionAiEmbedRequest request, CancellationToken ct = default);

    Task<FashionAiRecommendResponse> RecommendAsync(FashionAiRecommendRequest request, CancellationToken ct = default);
}
