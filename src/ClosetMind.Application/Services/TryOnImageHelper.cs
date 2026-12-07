using System.Buffers.Binary;
using System.Security.Cryptography;
using System.Text;
using ClosetMind.Application.Exceptions;
using ClosetMind.Application.Models;

namespace ClosetMind.Application.Services;

public static class TryOnImageHelper
{
    public const int MaxInputBytes = 8 * 1024 * 1024;
    public const int MaxOutputBytes = 20 * 1024 * 1024;
    public const int MaxImageDimension = 4096;
    public const long MaxImagePixels = 16_000_000L;

    public static async Task<GeneratedImage> ReadInputAsync(ImageUploadInput file, CancellationToken ct)
    {
        if (file.Length == 0) throw new AiProviderException(400, "Ảnh người và ảnh món không được rỗng.");
        if (file.Length > MaxInputBytes) throw new AiProviderException(413, "Mỗi ảnh tối đa 8 MB.");
        await using var stream = file.Content;
        var bytes = await ReadBoundedAsync(stream, MaxInputBytes, 413, ct);
        var type = DetectImageType(bytes) ?? throw new AiProviderException(400, "Ảnh cần là JPEG, PNG hoặc WebP.");
        ValidateImageDimensions(bytes, type);
        return new GeneratedImage(bytes, type);
    }

    public static string ComputeCacheKey(TryOnInput input, string? uid = null, string prefix = "tryon:")
    {
        using var hash = IncrementalHash.CreateHash(HashAlgorithmName.SHA256);
        var scope = string.IsNullOrWhiteSpace(uid) ? "anon" : uid.Trim();
        hash.AppendData(Encoding.UTF8.GetBytes($"v2|{scope}|{input.Category}|{input.GarmentPhotoType}|{input.Person.Content.Length}|"));
        hash.AppendData(input.Person.Content);
        hash.AppendData(Encoding.UTF8.GetBytes($"|{input.Garment.Content.Length}|"));
        hash.AppendData(input.Garment.Content);
        return prefix + Convert.ToHexStringLower(hash.GetHashAndReset());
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

    public static void ValidateImageDimensions(byte[] bytes, string contentType)
    {
        var dimensions = contentType switch
        {
            "image/png" => TryReadPngDimensions(bytes),
            "image/jpeg" => TryReadJpegDimensions(bytes),
            "image/webp" => TryReadWebpDimensions(bytes),
            _ => null
        };

        if (dimensions is not var (width, height) ||
            width <= 0 ||
            height <= 0 ||
            width > MaxImageDimension ||
            height > MaxImageDimension ||
            (long)width * height > MaxImagePixels)
        {
            throw new AiProviderException(400, "Ảnh không hợp lệ hoặc kích thước vượt giới hạn (tối đa 4096px và 16 MP).");
        }
    }

    private static (int Width, int Height)? TryReadPngDimensions(byte[] bytes)
    {
        if (bytes.Length < 24 || !bytes.AsSpan(12, 4).SequenceEqual("IHDR"u8))
            return null;
        var width = BinaryPrimitives.ReadUInt32BigEndian(bytes.AsSpan(16, 4));
        var height = BinaryPrimitives.ReadUInt32BigEndian(bytes.AsSpan(20, 4));
        if (width > int.MaxValue || height > int.MaxValue) return null;
        return ((int)width, (int)height);
    }

    private static (int Width, int Height)? TryReadJpegDimensions(byte[] bytes)
    {
        var i = 2;
        while (i + 3 < bytes.Length)
        {
            while (i < bytes.Length && bytes[i] != 0xFF) i++;
            while (i < bytes.Length && bytes[i] == 0xFF) i++;
            if (i >= bytes.Length) break;

            var marker = bytes[i++];
            if (marker is 0xD8 or 0xD9 or 0x00 or >= 0xD0 and <= 0xD7)
                continue;
            if (i + 1 >= bytes.Length) break;

            var segmentLength = BinaryPrimitives.ReadUInt16BigEndian(bytes.AsSpan(i, 2));
            if (segmentLength < 2 || i + segmentLength > bytes.Length)
                return null;

            var isSof = marker is >= 0xC0 and <= 0xCF && marker is not (0xC4 or 0xC8 or 0xCC);
            if (isSof)
            {
                if (segmentLength < 7 || i + 6 >= bytes.Length) return null;
                var height = BinaryPrimitives.ReadUInt16BigEndian(bytes.AsSpan(i + 3, 2));
                var width = BinaryPrimitives.ReadUInt16BigEndian(bytes.AsSpan(i + 5, 2));
                return (width, height);
            }

            i += segmentLength;
        }
        return null;
    }

    private static (int Width, int Height)? TryReadWebpDimensions(byte[] bytes)
    {
        if (bytes.Length < 30) return null;
        var chunk = bytes.AsSpan(12, 4);
        if (chunk.SequenceEqual("VP8X"u8))
        {
            var width = 1 + (bytes[24] | (bytes[25] << 8) | (bytes[26] << 16));
            var height = 1 + (bytes[27] | (bytes[28] << 8) | (bytes[29] << 16));
            return (width, height);
        }
        if (chunk.SequenceEqual("VP8 "u8))
        {
            if (bytes[23] != 0x9D || bytes[24] != 0x01 || bytes[25] != 0x2A) return null;
            var width = BinaryPrimitives.ReadUInt16LittleEndian(bytes.AsSpan(26, 2)) & 0x3FFF;
            var height = BinaryPrimitives.ReadUInt16LittleEndian(bytes.AsSpan(28, 2)) & 0x3FFF;
            return (width, height);
        }
        if (chunk.SequenceEqual("VP8L"u8))
        {
            if (bytes[20] != 0x2F) return null;
            var bits = BinaryPrimitives.ReadUInt32LittleEndian(bytes.AsSpan(21, 4));
            var width = (int)(bits & 0x3FFF) + 1;
            var height = (int)((bits >> 14) & 0x3FFF) + 1;
            return (width, height);
        }
        return null;
    }
}
