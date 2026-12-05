using ClosetMind.Api.Security;
using ClosetMind.Application.Models;
using ClosetMind.Application.Services;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.RateLimiting;

namespace ClosetMind.Api.Controllers;

[ApiController]
[Route("api/weekly-outfits")]
[EnableRateLimiting("ai-standard")]
public sealed class WeeklyOutfitsController(WeeklyOutfitService service, UsageQuotaGuard quota) : ControllerBase
{
    [HttpPost]
    [RequestSizeLimit(512 * 1024)]
    public async Task<ActionResult<WeeklyOutfitResponse>> Generate(
        WeeklyOutfitRequest request, CancellationToken ct)
    {
        quota.ConsumeStandard(UserIdentity.GetUid(User));
        return Ok(await service.GenerateAsync(request, ct));
    }

    [HttpPost("swap-day")]
    [RequestSizeLimit(512 * 1024)]
    public async Task<ActionResult<WeeklySwapDayResponse>> SwapDay(
        WeeklySwapDayRequest request, CancellationToken ct)
    {
        quota.ConsumeStandard(UserIdentity.GetUid(User));
        return Ok(await service.SwapDayAsync(request, ct));
    }
}
