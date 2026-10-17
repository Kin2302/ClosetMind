using System.ComponentModel.DataAnnotations;

namespace ClosetMind.Api.Models;

public sealed class TryOnRequest
{
    [Required]
    public IFormFile PersonImage { get; init; } = null!;

    [Required]
    public IFormFile GarmentImage { get; init; } = null!;

    [Required, RegularExpression("^(tops|bottoms|one-pieces)$")]
    public string Category { get; init; } = "";

    [Required, RegularExpression("^(model|flat-lay)$")]
    public string GarmentPhotoType { get; init; } = "model";
}

public sealed record GeneratedImage(byte[] Content, string ContentType);
