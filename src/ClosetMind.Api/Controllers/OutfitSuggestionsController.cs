using ClosetMind.Api.Models;
using ClosetMind.Api.Services;
using Microsoft.AspNetCore.Mvc;

namespace ClosetMind.Api.Controllers;

[ApiController]
[Route("api/outfit-suggestions")]
public sealed class OutfitSuggestionsController(GroqOutfitService service, OutfitPreferenceService preferences) : ControllerBase
{
    [HttpPost]
    [RequestSizeLimit(512 * 1024)]
    public async Task<ActionResult<OutfitSuggestionResponse>> Suggest(
        OutfitSuggestionRequest request, CancellationToken ct) => Ok(await service.SuggestAsync(request, ct));

    [HttpPost("preferences")]
    [RequestSizeLimit(512 * 1024)]
    public async Task<ActionResult<OutfitPreferenceAnalysis>> Analyze(
        OutfitSuggestionRequest request, CancellationToken ct) => Ok(await preferences.AnalyzeAsync(request, ct));
}
