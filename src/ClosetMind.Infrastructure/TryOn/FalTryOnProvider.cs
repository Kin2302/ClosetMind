using System.Net.Http.Headers;
using System.Net.Http.Json;
using System.Text.Json;
using ClosetMind.Application.Abstractions;
using ClosetMind.Application.Exceptions;
using ClosetMind.Application.Models;
using ClosetMind.Application.Options;
using ClosetMind.Application.Services;
using Microsoft.Extensions.Options;

namespace ClosetMind.Infrastructure.TryOn;

public sealed class FalTryOnProvider(IHttpClientFactory clients, IOptions<FalTryOnOptions> options) : ITryOnProvider
{
    private const int MaxMetadataBytes = 1024 * 1024;

    public string Name => "fal";
    public bool IsConfigured => !string.IsNullOrWhiteSpace(options.Value.ApiKey) && !string.IsNullOrWhiteSpace(options.Value.EndpointUrl);
    public int TimeoutSeconds => options.Value.TimeoutSeconds;

    public async Task<GeneratedImage> GenerateAsync(TryOnInput input, CancellationToken ct)
    {
        var settings = options.Value;
        using var client = clients.CreateClient("Fal");
        var payload = new
        {
            model_image = $"data:{input.Person.ContentType};base64,{Convert.ToBase64String(input.Person.Content)}",
            garment_image = $"data:{input.Garment.ContentType};base64,{Convert.ToBase64String(input.Garment.Content)}",
            category = input.Category,
            garment_photo_type = input.GarmentPhotoType,
            mode = "balanced"
        };
        using var message = new HttpRequestMessage(HttpMethod.Post, settings.EndpointUrl)
        {
            Content = JsonContent.Create(payload)
        };
        message.Headers.Authorization = new AuthenticationHeaderValue("Key", settings.ApiKey);
        using var response = await client.SendAsync(message, HttpCompletionOption.ResponseHeadersRead, ct);
        AiProviderException.EnsureSuccessStatusCode(response.StatusCode, response.IsSuccessStatusCode);

        try
        {
            var metaBytes = await TryOnImageHelper.ReadBoundedAsync(await response.Content.ReadAsStreamAsync(ct), MaxMetadataBytes, 502, ct);
            using var doc = JsonDocument.Parse(metaBytes);
            var url = doc.RootElement.GetProperty("images")[0].GetProperty("url").GetString();
            if (string.IsNullOrWhiteSpace(url) || !Uri.TryCreate(url, UriKind.Absolute, out var imageUri) ||
                imageUri.Scheme != "https" || !imageUri.IsDefaultPort || !string.IsNullOrEmpty(imageUri.UserInfo) ||
                !(imageUri.Host.Equals("fal.media", StringComparison.OrdinalIgnoreCase) ||
                  imageUri.Host.EndsWith(".fal.media", StringComparison.OrdinalIgnoreCase)))
                throw new AiProviderException(502, "Đường dẫn ảnh kết quả từ dịch vụ thử đồ không hợp lệ.");

            using var imageResponse = await client.GetAsync(imageUri, HttpCompletionOption.ResponseHeadersRead, ct);
            AiProviderException.EnsureSuccessStatusCode(imageResponse.StatusCode, imageResponse.IsSuccessStatusCode);
            if (imageResponse.Content.Headers.ContentLength > TryOnImageHelper.MaxOutputBytes)
                throw new AiProviderException(502, "Ảnh kết quả vượt giới hạn 20 MB.");
            var bytes = await TryOnImageHelper.ReadBoundedAsync(await imageResponse.Content.ReadAsStreamAsync(ct), TryOnImageHelper.MaxOutputBytes, 502, ct);
            var contentType = TryOnImageHelper.DetectImageType(bytes) ?? throw new AiProviderException(502, "Dịch vụ thử đồ không trả ảnh hợp lệ.");
            return new GeneratedImage(bytes, contentType);
        }
        catch (Exception error) when (error is JsonException or KeyNotFoundException or InvalidOperationException or IndexOutOfRangeException or UriFormatException)
        {
            throw new AiProviderException(502, "Dịch vụ thử đồ trả dữ liệu không hợp lệ hoặc đã đổi API.");
        }
    }
}
