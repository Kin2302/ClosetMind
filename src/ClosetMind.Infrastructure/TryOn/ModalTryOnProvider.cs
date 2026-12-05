using System.Net.Http.Headers;
using ClosetMind.Application.Abstractions;
using ClosetMind.Application.Exceptions;
using ClosetMind.Application.Models;
using ClosetMind.Application.Options;
using ClosetMind.Application.Services;
using Microsoft.Extensions.Options;

namespace ClosetMind.Infrastructure.TryOn;

public sealed class ModalTryOnProvider(IHttpClientFactory clients, IOptions<ModalTryOnOptions> options) : ITryOnProvider
{
    public string Name => "modal";
    public bool IsConfigured => !string.IsNullOrWhiteSpace(options.Value.EndpointUrl) && !string.IsNullOrWhiteSpace(options.Value.Secret);
    public int TimeoutSeconds => options.Value.TimeoutSeconds;

    public async Task<GeneratedImage> GenerateAsync(TryOnInput input, CancellationToken ct)
    {
        var settings = options.Value;
        using var client = clients.CreateClient("Modal");
        using var form = new MultipartFormDataContent();
        using var personContent = new ByteArrayContent(input.Person.Content);
        personContent.Headers.ContentType = new MediaTypeHeaderValue(input.Person.ContentType);
        using var garmentContent = new ByteArrayContent(input.Garment.Content);
        garmentContent.Headers.ContentType = new MediaTypeHeaderValue(input.Garment.ContentType);
        form.Add(personContent, "person_image", "person" + TryOnImageHelper.Extension(input.Person.ContentType));
        form.Add(garmentContent, "garment_image", "garment" + TryOnImageHelper.Extension(input.Garment.ContentType));
        form.Add(new StringContent(input.Category), "category");
        form.Add(new StringContent(input.GarmentPhotoType), "garment_photo_type");

        using var message = new HttpRequestMessage(HttpMethod.Post, settings.EndpointUrl) { Content = form };
        message.Headers.Authorization = new AuthenticationHeaderValue("Bearer", settings.Secret);
        using var response = await client.SendAsync(message, HttpCompletionOption.ResponseHeadersRead, ct);
        AiProviderException.EnsureSuccessStatusCode(response.StatusCode, response.IsSuccessStatusCode);
        if (response.Content.Headers.ContentLength > TryOnImageHelper.MaxOutputBytes)
            throw new AiProviderException(502, "Ảnh kết quả vượt giới hạn 20 MB.");
        var bytes = await TryOnImageHelper.ReadBoundedAsync(await response.Content.ReadAsStreamAsync(ct), TryOnImageHelper.MaxOutputBytes, 502, ct);
        var contentType = TryOnImageHelper.DetectImageType(bytes) ?? throw new AiProviderException(502, "Dịch vụ thử đồ không trả ảnh hợp lệ.");
        return new GeneratedImage(bytes, contentType);
    }
}
