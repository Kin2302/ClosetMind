using ClosetMind.Api.Models;
using ClosetMind.Api.Services;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.RateLimiting;

namespace ClosetMind.Api.Controllers;

[ApiController]
[Route("api/try-on")]
[EnableRateLimiting("ai-tryon")]
public sealed class TryOnController(TryOnService service) : ControllerBase
{
    [HttpPost]
    [Consumes("multipart/form-data")]
    [RequestSizeLimit(18 * 1024 * 1024)]
    [RequestFormLimits(MultipartBodyLengthLimit = 18 * 1024 * 1024)]
    public async Task<IActionResult> TryOn([FromForm] TryOnRequest request, CancellationToken ct)
    {
        var result = await service.TryOnAsync(request, ct);
        ct.ThrowIfCancellationRequested();
        Response.Headers.CacheControl = "no-store";
        Response.Headers["X-TryOn-Cache"] = result.FromCache ? "HIT" : "MISS";
        return File(result.Image.Content, result.Image.ContentType);
    }
}
