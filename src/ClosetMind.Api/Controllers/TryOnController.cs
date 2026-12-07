using ClosetMind.Api.Contracts;
using ClosetMind.Api.Security;
using ClosetMind.Application.Exceptions;
using ClosetMind.Application.Services;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.RateLimiting;

namespace ClosetMind.Api.Controllers;

[ApiController]
[Route("api/try-on")]
[EnableRateLimiting("ai-tryon")]
public sealed class TryOnController(
    TryOnService service,
    OutfitTryOnOrchestrator orchestrator,
    TryOnConcurrencyGate concurrencyGate,
    IHostEnvironment environment) : ControllerBase
{
    [HttpPost]
    [Consumes("multipart/form-data")]
    [RequestSizeLimit(18 * 1024 * 1024)]
    [RequestFormLimits(MultipartBodyLengthLimit = 18 * 1024 * 1024)]
    public async Task<IActionResult> TryOn([FromForm] TryOnFormRequest request, CancellationToken ct)
    {
        if (!request.ConsentConfirmed)
            throw new AiProviderException(400, "Cần xác nhận đồng ý gửi ảnh cá nhân trước khi thử đồ AI.");

        using var _ = concurrencyGate.TryEnter();
        var result = await service.TryOnAsync(request.ToCommand(), ct, UserIdentity.GetUid(User));
        ct.ThrowIfCancellationRequested();
        Response.Headers.CacheControl = "no-store";
        if (!environment.IsProduction())
            Response.Headers["X-TryOn-Cache"] = result.FromCache ? "HIT" : "MISS";
        return File(result.Image.Content, result.Image.ContentType);
    }

    [HttpPost("outfit")]
    [Consumes("multipart/form-data")]
    [RequestSizeLimit(42 * 1024 * 1024)]
    [RequestFormLimits(MultipartBodyLengthLimit = 42 * 1024 * 1024)]
    public async Task<IActionResult> TryOnOutfit([FromForm] OutfitTryOnFormRequest request, CancellationToken ct)
    {
        if (!request.ConsentConfirmed)
            throw new AiProviderException(400, "Cần xác nhận đồng ý gửi ảnh cá nhân trước khi thử đồ AI.");
        if (request.GarmentImages.Count is < 1 or > 4)
            throw new AiProviderException(400, "Thử đồ theo bộ cần từ 1 đến 4 món đồ.");

        using var _ = concurrencyGate.TryEnter();
        var result = await orchestrator.TryOnOutfitAsync(request.ToCommand(), ct, UserIdentity.GetUid(User));
        ct.ThrowIfCancellationRequested();
        Response.Headers.CacheControl = "no-store";
        if (!environment.IsProduction())
            Response.Headers["X-TryOn-Cache"] = result.CacheStatus;
        Response.Headers["X-TryOn-Stages"] = result.StagesSummary;
        if (!string.IsNullOrWhiteSpace(result.PartialReason))
            Response.Headers["X-TryOn-Partial"] = result.PartialReason;
        return File(result.Image.Content, result.Image.ContentType);
    }
}
