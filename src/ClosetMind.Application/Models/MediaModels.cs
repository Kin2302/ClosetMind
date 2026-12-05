using System.ComponentModel.DataAnnotations;

namespace ClosetMind.Application.Models;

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
    int MaxUploadBytes,
    string? Transformation = null,
    string? UploadPreset = null);

public sealed class DeleteMediaRequest
{
    [Required, StringLength(256)]
    public string PublicId { get; init; } = "";
}

public sealed record DeleteMediaResponse(bool Deleted, string Status);
