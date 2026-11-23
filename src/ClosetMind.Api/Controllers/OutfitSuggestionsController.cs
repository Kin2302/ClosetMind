using ClosetMind.Api.Models;
using ClosetMind.Api.Services;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.RateLimiting;

namespace ClosetMind.Api.Controllers;

[ApiController]
[Route("api/outfit-suggestions")]
[EnableRateLimiting("ai-standard")]
public sealed class OutfitSuggestionsController(GroqOutfitService service, OutfitPreferenceService preferences) : ControllerBase
{
    [HttpPost]
    [RequestSizeLimit(512 * 1024)]
    public async Task<ActionResult<OutfitSuggestionResponse>> Suggest(
        OutfitSuggestionRequest request, CancellationToken ct) =>
        Ok(await service.SuggestAsync(request, ct, UserIdentity.GetUid(User)));

    [HttpPost("preferences")]
    [RequestSizeLimit(512 * 1024)]
    public async Task<ActionResult<OutfitPreferenceAnalysis>> Analyze(
        OutfitSuggestionRequest request, CancellationToken ct) =>
        Ok(await preferences.AnalyzeAsync(request, ct, UserIdentity.GetUid(User)));
}
