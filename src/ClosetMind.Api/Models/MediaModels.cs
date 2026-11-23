using System.ComponentModel.DataAnnotations;

namespace ClosetMind.Api.Models;

public sealed class CloudinaryOptions
{
    public string CloudName { get; init; } = "";
    public string ApiKey { get; init; } = "";
    public string ApiSecret { get; init; } = "";
    public int MaxUploadBytes { get; init; } = 5 * 1024 * 1024;
}

public sealed class UploadSignatureRequest
{
    [Required, RegularExpression("^(garments|tryon-results)$")]
    public string Purpose { get; init; } = "";
}

public sealed record UploadSignatureResponse(
    string CloudName,
    string ApiKey,
    long Timestamp,
    string Signature,
    string Folder,
    string PublicId,
    string FullPublicId,
    string AllowedFormats,
    string UploadUrl,
    int MaxUploadBytes);

public sealed class DeleteMediaRequest
{
    [Required, StringLength(256)]
    public string PublicId { get; init; } = "";
}

public sealed record DeleteMediaResponse(bool Deleted, string Status);
