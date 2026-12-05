namespace ClosetMind.Application.Models;

public sealed record GeneratedImage(byte[] Content, string ContentType);

public sealed record TryOnInput(
    GeneratedImage Person,
    GeneratedImage Garment,
    string Category,
    string GarmentPhotoType);

public sealed record TryOnResult(GeneratedImage Image, bool FromCache, string Provider);

public sealed record OutfitTryOnResult(
    GeneratedImage Image,
    string CacheStatus,
    string StagesSummary,
    string? PartialReason = null);

public sealed record TryOnCommand(
    ImageUploadInput PersonImage,
    ImageUploadInput GarmentImage,
    string Category,
    string GarmentPhotoType);

public sealed record OutfitTryOnCommand(
    ImageUploadInput PersonImage,
    IReadOnlyList<ImageUploadInput> GarmentImages,
    IReadOnlyList<string> Categories,
    IReadOnlyList<string>? GarmentPhotoTypes);
