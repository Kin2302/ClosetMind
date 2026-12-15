using ClosetMind.Api.Security;
using ClosetMind.Application.Models;
using ClosetMind.Application.Services;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.RateLimiting;

namespace ClosetMind.Api.Controllers;

[ApiController]
[Route("api/garments")]
[EnableRateLimiting("ai-standard")]
public sealed class GarmentsController(GarmentEmbedService service, UsageQuotaGuard quota) : ControllerBase
{
    [HttpPost("embed")]
    [RequestSizeLimit(64 * 1024)]
    public async Task<ActionResult<GarmentEmbedResponse>> Embed(
        GarmentEmbedRequest request,
        CancellationToken ct)
    {
        quota.ConsumeStandard(UserIdentity.GetUid(User));
        var result = await service.EmbedAsync(request, ct);
        Response.Headers.CacheControl = "no-store";
        return Ok(result);
    }
}
