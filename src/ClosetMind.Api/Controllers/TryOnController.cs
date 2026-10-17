using ClosetMind.Api.Models;
using ClosetMind.Api.Services;
using Microsoft.AspNetCore.Mvc;

namespace ClosetMind.Api.Controllers;

[ApiController]
[Route("api/try-on")]
public sealed class TryOnController(FashnTryOnService service) : ControllerBase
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
        return File(result.Content, result.ContentType);
    }
}
