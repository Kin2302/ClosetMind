using ClosetMind.Api.Security;
using ClosetMind.Application.Abstractions;
using ClosetMind.Application.Exceptions;
using ClosetMind.Application.Models;
using ClosetMind.Application.Options;
using ClosetMind.Application.Services;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.RateLimiting;
using Microsoft.Extensions.Options;

namespace ClosetMind.Api.Controllers;

[ApiController]
[Route("api/media")]
[EnableRateLimiting("ai-standard")]
public sealed class MediaController(
    IMediaStorageService media,
    IOptions<AuthOptions> auth,
    UsageQuotaGuard quota) : ControllerBase
{
    [HttpPost("upload-signature")]
    [RequestSizeLimit(16 * 1024)]
    public ActionResult<UploadSignatureResponse> CreateUploadSignature(UploadSignatureRequest request)
    {
        var uid = ResolveUid();
        quota.ConsumeStandard(uid);
        Response.Headers.CacheControl = "no-store";
        return Ok(media.CreateUploadSignature(request, uid));
    }

    [HttpDelete]
    [RequestSizeLimit(16 * 1024)]
    public async Task<ActionResult<DeleteMediaResponse>> Delete(DeleteMediaRequest request, CancellationToken ct)
    {
        var uid = ResolveUid();
        return Ok(await media.DeleteAsync(request, uid, ct));
    }

    private string ResolveUid()
    {
        var uid = UserIdentity.GetUid(User);
        if (!string.IsNullOrWhiteSpace(uid)) return uid;
        if (!auth.Value.Enabled) return "local-dev";
        throw new AiProviderException(401, "Cần đăng nhập để quản lý ảnh.");
    }
}
