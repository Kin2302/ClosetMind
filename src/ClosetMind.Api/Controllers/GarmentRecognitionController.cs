using ClosetMind.Api.Models;
using ClosetMind.Api.Services;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.RateLimiting;

namespace ClosetMind.Api.Controllers;

[ApiController]
[Route("api/garment-recognition")]
[EnableRateLimiting("ai-standard")]
public sealed class GarmentRecognitionController(GarmentRecognitionService service) : ControllerBase
{
    [HttpPost]
    [Consumes("multipart/form-data")]
    [RequestSizeLimit(6 * 1024 * 1024)]
    [RequestFormLimits(MultipartBodyLengthLimit = 6 * 1024 * 1024)]
    public async Task<ActionResult<GarmentRecognitionResult>> Recognize([FromForm] GarmentRecognitionRequest request, CancellationToken ct)
    {
        var result = await service.RecognizeAsync(request.Image, ct);
        ct.ThrowIfCancellationRequested();
        Response.Headers.CacheControl = "no-store";
        return Ok(result);
    }
}
