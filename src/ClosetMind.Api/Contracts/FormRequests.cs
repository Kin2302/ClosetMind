using System.ComponentModel.DataAnnotations;
using ClosetMind.Application.Models;

namespace ClosetMind.Api.Contracts;

public sealed class GarmentRecognitionFormRequest
{
    [Required]
    public IFormFile Image { get; init; } = null!;

    public ImageUploadInput ToInput() => new(Image.OpenReadStream(), Image.Length);
}

public sealed class TryOnFormRequest
{
    [Required]
    public IFormFile PersonImage { get; init; } = null!;

    [Required]
    public IFormFile GarmentImage { get; init; } = null!;

    [Required, RegularExpression("^(tops|bottoms|one-pieces)$")]
    public string Category { get; init; } = "";

    [Required, RegularExpression("^(model|flat-lay)$")]
    public string GarmentPhotoType { get; init; } = "model";

    public bool ConsentConfirmed { get; init; }

    public TryOnCommand ToCommand() => new(
        new ImageUploadInput(PersonImage.OpenReadStream(), PersonImage.Length),
        new ImageUploadInput(GarmentImage.OpenReadStream(), GarmentImage.Length),
        Category,
        GarmentPhotoType);
}

public sealed class OutfitTryOnFormRequest
{
    [Required]
    public IFormFile PersonImage { get; init; } = null!;

    [Required]
    public List<IFormFile> GarmentImages { get; init; } = [];

    [Required]
    public List<string> Categories { get; init; } = [];

    public List<string>? GarmentPhotoTypes { get; init; }

    public bool ConsentConfirmed { get; init; }

    public OutfitTryOnCommand ToCommand() => new(
        new ImageUploadInput(PersonImage.OpenReadStream(), PersonImage.Length),
        GarmentImages.Select(file => new ImageUploadInput(file.OpenReadStream(), file.Length)).ToArray(),
        Categories,
        GarmentPhotoTypes);
}
