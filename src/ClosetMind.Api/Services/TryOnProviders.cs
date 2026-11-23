using System.Net;
using System.Net.Http.Headers;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using ClosetMind.Api.Models;
using Microsoft.Extensions.Caching.Memory;
using Microsoft.Extensions.Options;

namespace ClosetMind.Api.Services;

public sealed record TryOnInput(GeneratedImage Person, GeneratedImage Garment, string Category, string GarmentPhotoType);

public sealed record TryOnResult(GeneratedImage Image, bool FromCache, string Provider);

public interface ITryOnProvider
{
    string Name { get; }
    bool IsConfigured { get; }
    int TimeoutSeconds { get; }
    Task<GeneratedImage> GenerateAsync(TryOnInput input, CancellationToken ct);
}

public sealed class TryOnService(
    IEnumerable<ITryOnProvider> providers,
    IMemoryCache cache,
    IOptions<TryOnOptions> options)
{
    public async Task<TryOnResult> TryOnAsync(TryOnRequest request, CancellationToken ct)
    {
        ct.ThrowIfCancellationRequested();
        var settings = options.Value;
        var byName = providers.ToDictionary(p => p.Name, StringComparer.OrdinalIgnoreCase);
        var ordered = settings.ProviderOrder
            .Where(name => byName.TryGetValue(name, out var p) && p.IsConfigured)
            .Select(name => byName[name])
            .Distinct()
            .ToList();
        if (ordered.Count == 0)
            throw new AiProviderException(503, "Chưa cấu hình dịch vụ thử đồ (Modal/Fal/Fashn) trên API.");

        var person = await TryOnImageHelper.ReadInputAsync(request.PersonImage, ct);
        var garment = await TryOnImageHelper.ReadInputAsync(request.GarmentImage, ct);
        var input = new TryOnInput(person, garment, request.Category, request.GarmentPhotoType);
        var cacheKey = TryOnImageHelper.ComputeCacheKey(input);
        if (cache.TryGetValue<GeneratedImage>(cacheKey, out var cached) && cached is not null)
            return new TryOnResult(cached, FromCache: true, Provider: "cache");

        using var overallDeadline = CancellationTokenSource.CreateLinkedTokenSource(ct);
        overallDeadline.CancelAfter(TimeSpan.FromSeconds(settings.TimeoutSeconds));

        for (var i = 0; i < ordered.Count; i++)
        {
            var provider = ordered[i];
            var hasNext = i < ordered.Count - 1;
            using var providerDeadline = CancellationTokenSource.CreateLinkedTokenSource(overallDeadline.Token);
            providerDeadline.CancelAfter(TimeSpan.FromSeconds(provider.TimeoutSeconds));
            try
            {
                var image = await provider.GenerateAsync(input, providerDeadline.Token);
                overallDeadline.Token.ThrowIfCancellationRequested();
                cache.Set(cacheKey, image, new MemoryCacheEntryOptions
                {
                    AbsoluteExpirationRelativeToNow = TimeSpan.FromMinutes(settings.CacheTtlMinutes),
                    Size = Math.Max(1, image.Content.Length)
                });
                return new TryOnResult(image, FromCache: false, Provider: provider.Name);
            }
            catch (Exception error) when (hasNext && !ct.IsCancellationRequested && !overallDeadline.IsCancellationRequested && IsTransient(error))
            {
                continue;
            }
        }

        throw new AiProviderException(503, "Dịch vụ thử đồ hiện không khả dụng. Vui lòng thử lại sau.");
    }

    private static bool IsTransient(Exception error) => error switch
    {
        AiProviderException provider => provider.StatusCode is 429 or 502 or 503 or 504,
        HttpRequestException => true,
        OperationCanceledException => true,
        _ => false
    };
}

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
        AiProviderException.EnsureSuccess(response);
        if (response.Content.Headers.ContentLength > TryOnImageHelper.MaxOutputBytes)
            throw new AiProviderException(502, "Ảnh kết quả vượt giới hạn 20 MB.");
        var bytes = await TryOnImageHelper.ReadBoundedAsync(await response.Content.ReadAsStreamAsync(ct), TryOnImageHelper.MaxOutputBytes, 502, ct);
        var contentType = TryOnImageHelper.DetectImageType(bytes) ?? throw new AiProviderException(502, "Dịch vụ thử đồ không trả ảnh hợp lệ.");
        return new GeneratedImage(bytes, contentType);
    }
}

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
        AiProviderException.EnsureSuccess(response);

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
            AiProviderException.EnsureSuccess(imageResponse);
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

public sealed class HuggingFaceTryOnProvider(IHttpClientFactory clients, IOptions<FashnOptions> options) : ITryOnProvider
{
    private const string Space = "https://fashn-ai-fashn-vton-1-5.hf.space";

    public string Name => "huggingface";
    public bool IsConfigured => !string.IsNullOrWhiteSpace(options.Value.Token);
    public int TimeoutSeconds => options.Value.TimeoutSeconds;

    public async Task<GeneratedImage> GenerateAsync(TryOnInput input, CancellationToken ct)
    {
        var settings = options.Value;
        using var client = clients.CreateClient("Fashn");
        client.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue("Bearer", settings.Token);

        try
        {
            var functionId = await GetFunctionIdAsync(client, ct);
            var personPath = await UploadAsync(client, input.Person, "person", ct);
            var garmentPath = await UploadAsync(client, input.Garment, "garment", ct);
            var session = Guid.NewGuid().ToString("N");

            // FileData dùng đường dẫn do chính Space trả; không nhận URL tải từ client.
            object FileData(string path) => new { path, meta = new { _type = "gradio.FileData" } };
            var payload = new
            {
                data = new object[] { FileData(personPath), FileData(garmentPath), input.Category,
                    input.GarmentPhotoType, 50, 1.5, 42, true },
                fn_index = functionId,
                session_hash = session
            };
            using var joined = await client.PostAsJsonAsync($"{Space}/gradio_api/queue/join", payload, ct);
            if (joined.StatusCode == HttpStatusCode.ServiceUnavailable &&
                (await joined.Content.ReadAsStringAsync(ct)).Contains("Queue is full", StringComparison.OrdinalIgnoreCase))
                throw new AiProviderException(429, "Hàng đợi thử đồ đang đầy. Vui lòng thử lại sau.");
            AiProviderException.EnsureSuccess(joined);
            using var joinData = await JsonDocument.ParseAsync(await joined.Content.ReadAsStreamAsync(ct), cancellationToken: ct);
            var eventId = joinData.RootElement.GetProperty("event_id").GetString();
            if (string.IsNullOrWhiteSpace(eventId)) throw new JsonException();

            var resultUri = await WaitForResultAsync(client, session, eventId, ct);
            using var response = await client.GetAsync(resultUri, HttpCompletionOption.ResponseHeadersRead, ct);
            AiProviderException.EnsureSuccess(response);
            if (response.Content.Headers.ContentLength > TryOnImageHelper.MaxOutputBytes)
                throw new AiProviderException(502, "Ảnh kết quả vượt giới hạn 20 MB.");
            var bytes = await TryOnImageHelper.ReadBoundedAsync(await response.Content.ReadAsStreamAsync(ct), TryOnImageHelper.MaxOutputBytes, 502, ct);
            var contentType = TryOnImageHelper.DetectImageType(bytes) ?? throw new AiProviderException(502, "Dịch vụ thử đồ không trả ảnh hợp lệ.");
            ct.ThrowIfCancellationRequested();
            return new GeneratedImage(bytes, contentType);
        }
        catch (Exception error) when (error is JsonException or KeyNotFoundException or InvalidOperationException or IndexOutOfRangeException or UriFormatException)
        {
            throw new AiProviderException(502, "Dịch vụ thử đồ trả dữ liệu không hợp lệ hoặc đã đổi API.");
        }
    }

    private static async Task<int> GetFunctionIdAsync(HttpClient client, CancellationToken ct)
    {
        using var response = await client.GetAsync($"{Space}/config", ct);
        AiProviderException.EnsureSuccess(response);
        using var config = await JsonDocument.ParseAsync(await response.Content.ReadAsStreamAsync(ct), cancellationToken: ct);
        foreach (var dependency in config.RootElement.GetProperty("dependencies").EnumerateArray())
        {
            if (dependency.TryGetProperty("api_name", out var name) && name.ValueKind == JsonValueKind.String &&
                name.GetString()?.TrimStart('/') == "try_on")
                return dependency.GetProperty("id").GetInt32();
        }
        throw new AiProviderException(502, "Space thử đồ chưa cung cấp endpoint try_on.");
    }

    private static async Task<string> UploadAsync(HttpClient client, GeneratedImage image, string name, CancellationToken ct)
    {
        using var form = new MultipartFormDataContent();
        using var content = new ByteArrayContent(image.Content);
        content.Headers.ContentType = new MediaTypeHeaderValue(image.ContentType);
        form.Add(content, "files", name + TryOnImageHelper.Extension(image.ContentType));
        using var response = await client.PostAsync($"{Space}/gradio_api/upload", form, ct);
        AiProviderException.EnsureSuccess(response);
        using var paths = await JsonDocument.ParseAsync(await response.Content.ReadAsStreamAsync(ct), cancellationToken: ct);
        var path = paths.RootElement[0].GetString();
        if (string.IsNullOrWhiteSpace(path)) throw new JsonException();
        return path;
    }

    private static async Task<Uri> WaitForResultAsync(HttpClient client, string session, string eventId, CancellationToken ct)
    {
        using var response = await client.GetAsync($"{Space}/gradio_api/queue/data?session_hash={session}", HttpCompletionOption.ResponseHeadersRead, ct);
        AiProviderException.EnsureSuccess(response);
        using var reader = new StreamReader(await response.Content.ReadAsStreamAsync(ct));
        while (await reader.ReadLineAsync(ct) is { } line)
        {
            if (!line.StartsWith("data:", StringComparison.Ordinal)) continue;
            if (line.Length > 1024 * 1024) throw new JsonException();
            using var data = JsonDocument.Parse(line[5..].Trim());
            var message = data.RootElement;
            if (!message.TryGetProperty("msg", out var kind)) continue;
            if (message.TryGetProperty("event_id", out var receivedId) && receivedId.GetString() != eventId) continue;

            switch (kind.GetString())
            {
                case "queue_full":
                    throw new AiProviderException(429, "Hàng đợi thử đồ đang đầy. Vui lòng thử lại sau.");
                case "unexpected_error":
                case "server_stopped":
                    throw new AiProviderException(502, "Dịch vụ thử đồ đã gián đoạn. Vui lòng thử lại sau.");
                case "process_completed":
                    if (!message.TryGetProperty("success", out var success) || success.ValueKind != JsonValueKind.True)
                        throw ProviderFailure(message);
                    var image = message.GetProperty("output").GetProperty("data")[0];
                    return GetResultUri(image);
            }
        }
        throw new AiProviderException(502, "Kết nối thử đồ kết thúc trước khi có ảnh. Bạn có thể chủ động thử lại.");
    }

    private static AiProviderException ProviderFailure(JsonElement message)
    {
        // Chỉ dùng nội dung lỗi để phân loại quota; không trả nguyên văn ra app/log.
        var raw = message.TryGetProperty("output", out var output) ? output.ToString() : "";
        if (raw.Contains("quota", StringComparison.OrdinalIgnoreCase) || raw.Contains("rate limit", StringComparison.OrdinalIgnoreCase))
            return new AiProviderException(429, "Dịch vụ thử đồ đã hết quota hoặc đang giới hạn lượt dùng. Vui lòng thử lại sau.");
        return new AiProviderException(502, "AI chưa tạo được ảnh thử đồ. Bạn có thể chủ động thử lại.");
    }

    private static Uri GetResultUri(JsonElement image)
    {
        string? url = null;
        if (image.TryGetProperty("url", out var remote) && remote.ValueKind == JsonValueKind.String)
            url = remote.GetString();
        if (string.IsNullOrWhiteSpace(url) && image.TryGetProperty("path", out var path) && path.ValueKind == JsonValueKind.String)
            url = $"{Space}/gradio_api/file={Uri.EscapeDataString(path.GetString()!)}";
        if (string.IsNullOrWhiteSpace(url)) throw new JsonException();
        var uri = new Uri(new Uri(Space), url);
        if (uri.Scheme != "https" || uri.Host != new Uri(Space).Host || !uri.IsDefaultPort ||
            !string.IsNullOrEmpty(uri.UserInfo) || !uri.AbsolutePath.StartsWith("/gradio_api/file=", StringComparison.Ordinal))
            throw new AiProviderException(502, "Đường dẫn ảnh kết quả từ dịch vụ thử đồ không hợp lệ.");
        return uri;
    }
}

internal static class TryOnImageHelper
{
    public const int MaxInputBytes = 8 * 1024 * 1024;
    public const int MaxOutputBytes = 20 * 1024 * 1024;

    public static async Task<GeneratedImage> ReadInputAsync(IFormFile file, CancellationToken ct)
    {
        if (file.Length == 0) throw new AiProviderException(400, "Ảnh người và ảnh món không được rỗng.");
        if (file.Length > MaxInputBytes) throw new AiProviderException(413, "Mỗi ảnh tối đa 8 MB.");
        await using var stream = file.OpenReadStream();
        var bytes = await ReadBoundedAsync(stream, MaxInputBytes, 413, ct);
        var type = DetectImageType(bytes) ?? throw new AiProviderException(400, "Ảnh cần là JPEG, PNG hoặc WebP.");
        return new GeneratedImage(bytes, type);
    }

    public static string ComputeCacheKey(TryOnInput input)
    {
        using var hash = IncrementalHash.CreateHash(HashAlgorithmName.SHA256);
        hash.AppendData(Encoding.UTF8.GetBytes($"v1|{input.Category}|{input.GarmentPhotoType}|{input.Person.Content.Length}|"));
        hash.AppendData(input.Person.Content);
        hash.AppendData(Encoding.UTF8.GetBytes($"|{input.Garment.Content.Length}|"));
        hash.AppendData(input.Garment.Content);
        return "tryon:" + Convert.ToHexStringLower(hash.GetHashAndReset());
    }

    public static async Task<byte[]> ReadBoundedAsync(Stream stream, int limit, int errorStatus, CancellationToken ct)
    {
        using var result = new MemoryStream();
        var buffer = new byte[64 * 1024];
        int count;
        while ((count = await stream.ReadAsync(buffer, ct)) != 0)
        {
            if (result.Length + count > limit) throw new AiProviderException(errorStatus, "Ảnh vượt giới hạn dung lượng cho phép.");
            result.Write(buffer, 0, count);
        }
        return result.ToArray();
    }

    public static string Extension(string contentType) => contentType switch
    {
        "image/png" => ".png",
        "image/webp" => ".webp",
        _ => ".jpg"
    };

    public static string? DetectImageType(byte[] bytes)
    {
        if (bytes.AsSpan().StartsWith(new byte[] { 137, 80, 78, 71, 13, 10, 26, 10 })) return "image/png";
        if (bytes.AsSpan().StartsWith(new byte[] { 255, 216, 255 })) return "image/jpeg";
        if (bytes.Length >= 12 && bytes.AsSpan(0, 4).SequenceEqual("RIFF"u8) && bytes.AsSpan(8, 4).SequenceEqual("WEBP"u8)) return "image/webp";
        return null;
    }
}
