using System.Net.Http.Headers;
using System.Text.Json;
using ClosetMind.Api.Models;
using Microsoft.Extensions.Options;

namespace ClosetMind.Api.Services;

public sealed class FashnTryOnService(IHttpClientFactory clients, IOptions<FashnOptions> options)
{
    private const string Space = "https://fashn-ai-fashn-vton-1-5.hf.space";
    private const int MaxInputBytes = 8 * 1024 * 1024;
    private const int MaxOutputBytes = 20 * 1024 * 1024;

    public async Task<GeneratedImage> TryOnAsync(TryOnRequest request, CancellationToken ct)
    {
        var settings = options.Value;
        if (string.IsNullOrWhiteSpace(settings.Token))
            throw new AiProviderException(503, "Chưa cấu hình Fashn:Token trên API.");

        // Một deadline chung cho cả upload, queue, inference và tải kết quả.
        using var deadline = CancellationTokenSource.CreateLinkedTokenSource(ct);
        deadline.CancelAfter(TimeSpan.FromSeconds(settings.TimeoutSeconds));
        using var client = clients.CreateClient("Fashn");
        client.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue("Bearer", settings.Token);
        var token = deadline.Token;

        try
        {
            var person = await ReadInputAsync(request.PersonImage, token);
            var garment = await ReadInputAsync(request.GarmentImage, token);
            var functionId = await GetFunctionIdAsync(client, token);
            var personPath = await UploadAsync(client, person, "person", token);
            var garmentPath = await UploadAsync(client, garment, "garment", token);
            var session = Guid.NewGuid().ToString("N");

            // FileData dùng đường dẫn do chính Space trả; không nhận URL tải từ client.
            object FileData(string path) => new { path, meta = new { _type = "gradio.FileData" } };
            var payload = new
            {
                data = new object[] { FileData(personPath), FileData(garmentPath), request.Category,
                    request.GarmentPhotoType, 50, 1.5, 42, true },
                fn_index = functionId,
                session_hash = session
            };
            using var joined = await client.PostAsJsonAsync($"{Space}/gradio_api/queue/join", payload, token);
            if (joined.StatusCode == System.Net.HttpStatusCode.ServiceUnavailable &&
                (await joined.Content.ReadAsStringAsync(token)).Contains("Queue is full", StringComparison.OrdinalIgnoreCase))
                throw new AiProviderException(429, "Hàng đợi thử đồ đang đầy. Vui lòng thử lại sau.");
            AiProviderException.EnsureSuccess(joined);
            using var joinData = await JsonDocument.ParseAsync(await joined.Content.ReadAsStreamAsync(token), cancellationToken: token);
            var eventId = joinData.RootElement.GetProperty("event_id").GetString();
            if (string.IsNullOrWhiteSpace(eventId)) throw new JsonException();

            var resultUri = await WaitForResultAsync(client, session, eventId, token);
            using var response = await client.GetAsync(resultUri, HttpCompletionOption.ResponseHeadersRead, token);
            AiProviderException.EnsureSuccess(response);
            if (response.Content.Headers.ContentLength > MaxOutputBytes)
                throw new AiProviderException(502, "Ảnh kết quả vượt giới hạn 20 MB.");
            var bytes = await ReadBoundedAsync(await response.Content.ReadAsStreamAsync(token), MaxOutputBytes, 502, token);
            var contentType = DetectImageType(bytes) ?? throw new AiProviderException(502, "Dịch vụ thử đồ không trả ảnh hợp lệ.");
            token.ThrowIfCancellationRequested();
            return new GeneratedImage(bytes, contentType);
        }
        catch (Exception error) when (error is JsonException or KeyNotFoundException or InvalidOperationException or IndexOutOfRangeException or UriFormatException)
        {
            throw new AiProviderException(502, "Dịch vụ thử đồ trả dữ liệu không hợp lệ hoặc đã đổi API.");
        }
    }

    private static async Task<GeneratedImage> ReadInputAsync(IFormFile file, CancellationToken ct)
    {
        if (file.Length == 0) throw new AiProviderException(400, "Ảnh người và ảnh món không được rỗng.");
        if (file.Length > MaxInputBytes) throw new AiProviderException(413, "Mỗi ảnh tối đa 8 MB.");
        await using var stream = file.OpenReadStream();
        var bytes = await ReadBoundedAsync(stream, MaxInputBytes, 413, ct);
        var type = DetectImageType(bytes) ?? throw new AiProviderException(400, "Ảnh cần là JPEG, PNG hoặc WebP.");
        return new GeneratedImage(bytes, type);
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
        var extension = image.ContentType switch { "image/png" => ".png", "image/webp" => ".webp", _ => ".jpg" };
        form.Add(content, "files", name + extension);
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

    private static async Task<byte[]> ReadBoundedAsync(Stream stream, int limit, int errorStatus, CancellationToken ct)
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

    private static string? DetectImageType(byte[] bytes)
    {
        if (bytes.AsSpan().StartsWith(new byte[] { 137, 80, 78, 71, 13, 10, 26, 10 })) return "image/png";
        if (bytes.AsSpan().StartsWith(new byte[] { 255, 216, 255 })) return "image/jpeg";
        if (bytes.Length >= 12 && bytes.AsSpan(0, 4).SequenceEqual("RIFF"u8) && bytes.AsSpan(8, 4).SequenceEqual("WEBP"u8)) return "image/webp";
        return null;
    }
}
