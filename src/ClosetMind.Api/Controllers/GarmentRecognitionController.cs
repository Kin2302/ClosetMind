using ClosetMind.Api.Contracts;
using ClosetMind.Api.Security;
using ClosetMind.Application.Models;
using ClosetMind.Application.Services;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.RateLimiting;

namespace ClosetMind.Api.Controllers;

[ApiController]
[Route("api/garment-recognition")]
[EnableRateLimiting("ai-standard")]
public sealed class GarmentRecognitionController(GarmentRecognitionService service, UsageQuotaGuard quota) : ControllerBase
{
    [HttpPost]
    [Consumes("multipart/form-data")]
    [RequestSizeLimit(6 * 1024 * 1024)]
    [RequestFormLimits(MultipartBodyLengthLimit = 6 * 1024 * 1024)]
    public async Task<ActionResult<GarmentRecognitionResult>> Recognize([FromForm] GarmentRecognitionFormRequest request, CancellationToken ct)
    {
        quota.ConsumeStandard(UserIdentity.GetUid(User));
        var result = await service.RecognizeAsync(request.ToInput(), ct);
        ct.ThrowIfCancellationRequested();
        Response.Headers.CacheControl = "no-store";
        return Ok(result);
    }
}
