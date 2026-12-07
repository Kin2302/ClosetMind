using System.Net;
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
                data = new object[]
                {
                    FileData(personPath), FileData(garmentPath), input.Category,
                    input.GarmentPhotoType, 50, 1.5, 42, true
                },
                fn_index = functionId,
                session_hash = session
            };
            using var joined = await client.PostAsJsonAsync($"{Space}/gradio_api/queue/join", payload, ct);
            if (joined.StatusCode == HttpStatusCode.ServiceUnavailable)
            {
                var errBytes = await TryOnImageHelper.ReadBoundedAsync(
                    await joined.Content.ReadAsStreamAsync(ct), 64 * 1024, 502, ct);
                if (System.Text.Encoding.UTF8.GetString(errBytes).Contains("Queue is full", StringComparison.OrdinalIgnoreCase))
                    throw new AiProviderException(429, "Hàng đợi thử đồ đang đầy. Vui lòng thử lại sau.");
            }
            AiProviderException.EnsureSuccessStatusCode(joined.StatusCode, joined.IsSuccessStatusCode);
            var joinBytes = await TryOnImageHelper.ReadBoundedAsync(
                await joined.Content.ReadAsStreamAsync(ct), 2 * 1024 * 1024, 502, ct);
            using var joinData = JsonDocument.Parse(joinBytes);
            var eventId = joinData.RootElement.GetProperty("event_id").GetString();
            if (string.IsNullOrWhiteSpace(eventId)) throw new JsonException();

            var resultUri = await WaitForResultAsync(client, session, eventId, ct);
            using var response = await client.GetAsync(resultUri, HttpCompletionOption.ResponseHeadersRead, ct);
            AiProviderException.EnsureSuccessStatusCode(response.StatusCode, response.IsSuccessStatusCode);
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
        AiProviderException.EnsureSuccessStatusCode(response.StatusCode, response.IsSuccessStatusCode);
        var configBytes = await TryOnImageHelper.ReadBoundedAsync(
            await response.Content.ReadAsStreamAsync(ct), 2 * 1024 * 1024, 502, ct);
        using var config = JsonDocument.Parse(configBytes);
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
        AiProviderException.EnsureSuccessStatusCode(response.StatusCode, response.IsSuccessStatusCode);
        var uploadBytes = await TryOnImageHelper.ReadBoundedAsync(
            await response.Content.ReadAsStreamAsync(ct), 2 * 1024 * 1024, 502, ct);
        using var paths = JsonDocument.Parse(uploadBytes);
        var path = paths.RootElement[0].GetString();
        if (string.IsNullOrWhiteSpace(path)) throw new JsonException();
        return path;
    }

    private static async Task<Uri> WaitForResultAsync(HttpClient client, string session, string eventId, CancellationToken ct)
    {
        using var response = await client.GetAsync($"{Space}/gradio_api/queue/data?session_hash={session}", HttpCompletionOption.ResponseHeadersRead, ct);
        AiProviderException.EnsureSuccessStatusCode(response.StatusCode, response.IsSuccessStatusCode);
        using var reader = new StreamReader(await response.Content.ReadAsStreamAsync(ct));
        var eventCount = 0;
        var totalChars = 0;
        while (await reader.ReadLineAsync(ct) is { } line)
        {
            eventCount++;
            totalChars += line.Length;
            if (eventCount > 2000 || totalChars > 4 * 1024 * 1024)
                throw new JsonException();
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
