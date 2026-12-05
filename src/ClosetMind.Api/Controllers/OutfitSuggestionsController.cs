using ClosetMind.Api.Security;
using ClosetMind.Application.Models;
using ClosetMind.Application.Services;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.RateLimiting;

namespace ClosetMind.Api.Controllers;

[ApiController]
[Route("api/outfit-suggestions")]
[EnableRateLimiting("ai-standard")]
public sealed class OutfitSuggestionsController(
    OutfitSuggestionService service,
    OutfitPreferenceService preferences,
    UsageQuotaGuard quota) : ControllerBase
{
    [HttpPost]
    [RequestSizeLimit(512 * 1024)]
    public async Task<ActionResult<OutfitSuggestionResponse>> Suggest(
        OutfitSuggestionRequest request, CancellationToken ct)
    {
        var uid = UserIdentity.GetUid(User);
        quota.ConsumeStandard(uid);
        return Ok(await service.SuggestAsync(request, ct, uid));
    }

    [HttpPost("preferences")]
    [RequestSizeLimit(512 * 1024)]
    public async Task<ActionResult<OutfitPreferenceAnalysis>> Analyze(
        OutfitSuggestionRequest request, CancellationToken ct)
    {
        var uid = UserIdentity.GetUid(User);
        quota.ConsumeStandard(uid);
        return Ok(await preferences.AnalyzeAsync(request, ct, uid));
    }
}
