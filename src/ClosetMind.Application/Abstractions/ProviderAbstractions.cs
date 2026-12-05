using ClosetMind.Application.Models;

namespace ClosetMind.Application.Abstractions;

public interface IGarmentVisionProvider
{
    string Name { get; }
    bool IsConfigured { get; }
    Task<GarmentRecognitionResult> RecognizeAsync(string base64Image, string mimeType, CancellationToken ct);
}

public interface ITryOnProvider
{
    string Name { get; }
    bool IsConfigured { get; }
    int TimeoutSeconds { get; }
    Task<GeneratedImage> GenerateAsync(TryOnInput input, CancellationToken ct);
}

public interface IOmniTryProvider
{
    bool IsConfigured { get; }
    int TimeoutSeconds { get; }
    Task<GeneratedImage> GenerateAsync(TryOnInput input, CancellationToken ct);
}

public interface IWeatherProvider
{
    Task<WeatherLookupResult> GetDailyForecastAsync(WeeklyLocation? location, CancellationToken ct);
}

public interface IMediaStorageService
{
    UploadSignatureResponse CreateUploadSignature(UploadSignatureRequest request, string uid);
    Task<DeleteMediaResponse> DeleteAsync(DeleteMediaRequest request, string uid, CancellationToken ct);
}
