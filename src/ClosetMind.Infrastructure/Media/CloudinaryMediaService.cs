using System.Diagnostics;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using System.Text.RegularExpressions;
using ClosetMind.Application.Abstractions;
using ClosetMind.Application.Exceptions;
using ClosetMind.Application.Models;
using ClosetMind.Application.Options;
using ClosetMind.Application.Services;
using Microsoft.Extensions.Options;

namespace ClosetMind.Infrastructure.Media;

public sealed partial class CloudinaryMediaService(
    IHttpClientFactory clients,
    IOptions<CloudinaryOptions> options,
    TimeProvider time,
    SystemTelemetryTracker telemetry) : IMediaStorageService
{
    private const string AllowedFormats = "jpg,jpeg,png,webp";

    [GeneratedRegex("^[A-Za-z0-9_-]{1,128}$")]
    private static partial Regex SafeUidRegex();

    [GeneratedRegex("^[A-Za-z0-9_/-]{1,256}$")]
    private static partial Regex SafePublicIdRegex();

    public UploadSignatureResponse CreateUploadSignature(UploadSignatureRequest request, string uid)
    {
        var start = Stopwatch.GetTimestamp();
        var settings = RequireConfigured();
        var cleanUid = ValidateUid(uid);
        var folder = $"closetmind/{cleanUid}/{request.Purpose}";
        var publicId = Guid.NewGuid().ToString("N");
        var timestamp = time.GetUtcNow().ToUnixTimeSeconds();
        var transformation = string.IsNullOrWhiteSpace(settings.UploadTransformation)
            ? null
            : settings.UploadTransformation.Trim();
        var uploadPreset = string.IsNullOrWhiteSpace(settings.UploadPreset)
            ? null
            : settings.UploadPreset.Trim();

        var signParams = new SortedDictionary<string, string>(StringComparer.Ordinal)
        {
            ["allowed_formats"] = AllowedFormats,
            ["folder"] = folder,
            ["public_id"] = publicId,
            ["timestamp"] = timestamp.ToString()
        };
        if (transformation is not null)
            signParams["transformation"] = transformation;
        if (uploadPreset is not null)
            signParams["upload_preset"] = uploadPreset;

        var signature = Sign(signParams, settings.ApiSecret);
        telemetry.RecordProviderAttempt("media:cloudinary", true, Stopwatch.GetElapsedTime(start).TotalMilliseconds);

        return new UploadSignatureResponse(
            CloudName: settings.CloudName,
            ApiKey: settings.ApiKey,
            Timestamp: timestamp,
            Signature: signature,
            Folder: folder,
            PublicId: publicId,
            FullPublicId: $"{folder}/{publicId}",
            AllowedFormats: AllowedFormats,
            UploadUrl: $"https://api.cloudinary.com/v1_1/{settings.CloudName}/image/upload",
            MaxUploadBytes: settings.MaxUploadBytes,
            Transformation: transformation,
            UploadPreset: uploadPreset);
    }

    public async Task<DeleteMediaResponse> DeleteAsync(DeleteMediaRequest request, string uid, CancellationToken ct)
    {
        ct.ThrowIfCancellationRequested();
        var settings = RequireConfigured();
        var cleanUid = ValidateUid(uid);
        var publicId = request.PublicId.Trim();
        var garmentsPrefix = $"closetmind/{cleanUid}/garments/";
        var tryOnPrefix = $"closetmind/{cleanUid}/tryon-results/";
        if (!SafePublicIdRegex().IsMatch(publicId) ||
            publicId.Contains("..", StringComparison.Ordinal) ||
            !(publicId.StartsWith(garmentsPrefix, StringComparison.Ordinal) ||
              publicId.StartsWith(tryOnPrefix, StringComparison.Ordinal)))
            throw new AiProviderException(403, "Không có quyền xóa ảnh ngoài thư mục tủ đồ của bạn.");

        var timestamp = time.GetUtcNow().ToUnixTimeSeconds();
        var signature = Sign(new SortedDictionary<string, string>(StringComparer.Ordinal)
        {
            ["invalidate"] = "true",
            ["public_id"] = publicId,
            ["timestamp"] = timestamp.ToString()
        }, settings.ApiSecret);

        var start = Stopwatch.GetTimestamp();
        try
        {
            using var client = clients.CreateClient("Cloudinary");
            using var body = new FormUrlEncodedContent(new Dictionary<string, string>
            {
                ["public_id"] = publicId,
                ["timestamp"] = timestamp.ToString(),
                ["invalidate"] = "true",
                ["api_key"] = settings.ApiKey,
                ["signature"] = signature
            });
            using var response = await client.PostAsync(
                $"https://api.cloudinary.com/v1_1/{settings.CloudName}/image/destroy", body, ct);
            AiProviderException.EnsureSuccessStatusCode(response.StatusCode, response.IsSuccessStatusCode);

            var bytes = await TryOnImageHelper.ReadBoundedAsync(
                await response.Content.ReadAsStreamAsync(ct),
                64 * 1024,
                502,
                ct);
            using var doc = JsonDocument.Parse(bytes);
            var status = doc.RootElement.GetProperty("result").GetString() ?? "";
            if (status is not ("ok" or "not found"))
                throw new AiProviderException(502, "Không xóa được ảnh trên máy chủ lưu trữ. Vui lòng thử lại.");
            telemetry.RecordProviderAttempt("media:cloudinary", true, Stopwatch.GetElapsedTime(start).TotalMilliseconds);
            return new DeleteMediaResponse(Deleted: status == "ok", Status: status);
        }
        catch (Exception error) when (error is JsonException or KeyNotFoundException or InvalidOperationException)
        {
            var mapped = new AiProviderException(502, "Phản hồi xóa ảnh không hợp lệ. Vui lòng thử lại.");
            if (!ct.IsCancellationRequested)
                telemetry.RecordProviderAttempt("media:cloudinary", false, Stopwatch.GetElapsedTime(start).TotalMilliseconds, mapped.StatusCode);
            throw mapped;
        }
        catch (Exception error)
        {
            if (!ct.IsCancellationRequested)
                telemetry.RecordProviderAttempt("media:cloudinary", false, Stopwatch.GetElapsedTime(start).TotalMilliseconds, SystemTelemetryTracker.ExtractSafeStatusCode(error));
            throw;
        }
    }

    internal static string Sign(SortedDictionary<string, string> parameters, string apiSecret)
    {
        var canonical = string.Join("&", parameters.Select(kv => $"{kv.Key}={kv.Value}"));
        var hash = SHA1.HashData(Encoding.UTF8.GetBytes(canonical + apiSecret));
        return Convert.ToHexStringLower(hash);
    }

    private CloudinaryOptions RequireConfigured()
    {
        var settings = options.Value;
        if (string.IsNullOrWhiteSpace(settings.CloudName) ||
            string.IsNullOrWhiteSpace(settings.ApiKey) ||
            string.IsNullOrWhiteSpace(settings.ApiSecret))
            throw new AiProviderException(503, "Chưa cấu hình Cloudinary trên API.");
        return settings;
    }

    private static string ValidateUid(string uid)
    {
        if (!SafeUidRegex().IsMatch(uid))
            throw new AiProviderException(403, "Định danh người dùng không hợp lệ.");
        return uid;
    }
}
