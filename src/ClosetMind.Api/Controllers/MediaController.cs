using ClosetMind.Api.Models;
using ClosetMind.Api.Services;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.RateLimiting;
using Microsoft.Extensions.Options;

namespace ClosetMind.Api.Controllers;

[ApiController]
[Route("api/media")]
[EnableRateLimiting("ai-standard")]
public sealed class MediaController(CloudinaryMediaService media, IOptions<AuthOptions> auth) : ControllerBase
{
    [HttpPost("upload-signature")]
    [RequestSizeLimit(16 * 1024)]
    public ActionResult<UploadSignatureResponse> CreateUploadSignature(UploadSignatureRequest request)
    {
        var uid = ResolveUid();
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
