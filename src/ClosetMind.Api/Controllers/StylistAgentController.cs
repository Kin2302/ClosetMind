using ClosetMind.Api.Security;
using ClosetMind.Application.Models;
using ClosetMind.Application.Services;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.RateLimiting;

namespace ClosetMind.Api.Controllers;

[ApiController]
[Route("api/stylist-agent")]
[EnableRateLimiting("ai-standard")]
public sealed class StylistAgentController(StylistAgentService service, UsageQuotaGuard quota) : ControllerBase
{
    [HttpPost("travel-pack")]
    [RequestSizeLimit(512 * 1024)]
    public async Task<ActionResult<TravelPackResponse>> GenerateTravelPack(
        TravelPackRequest request, CancellationToken ct)
    {
        quota.ConsumeStandard(UserIdentity.GetUid(User));
        return Ok(await service.GenerateTravelPackAsync(request, ct));
    }

    [HttpPost("travel-pack/swap-day")]
    [RequestSizeLimit(512 * 1024)]
    public async Task<ActionResult<TravelSwapDayResponse>> SwapTravelDay(
        TravelSwapDayRequest request, CancellationToken ct)
    {
        quota.ConsumeStandard(UserIdentity.GetUid(User));
        return Ok(await service.SwapTravelDayAsync(request, ct));
    }
}
