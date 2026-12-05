using System.Net;

namespace ClosetMind.Application.Exceptions;

// Chỉ chứa thông báo an toàn cho app; không đưa body lỗi hoặc token provider ra ngoài.
public sealed class AiProviderException(int statusCode, string message, bool isTransient = false)
    : Exception(message)
{
    public int StatusCode { get; } = statusCode;
    public bool IsTransient { get; } = isTransient;

    public static void EnsureSuccessStatusCode(HttpStatusCode statusCode, bool isSuccessStatusCode)
    {
        if (isSuccessStatusCode) return;
        // Không đọc hoặc ghi log body lỗi: provider có thể trả lại thông tin request.
        throw statusCode switch
        {
            HttpStatusCode.TooManyRequests => new AiProviderException(
                429,
                "Dịch vụ AI đang giới hạn lượt dùng. Vui lòng thử lại sau.",
                isTransient: true),
            HttpStatusCode.Unauthorized or HttpStatusCode.Forbidden => new AiProviderException(
                503,
                "Khóa AI chưa hợp lệ hoặc tài khoản chưa có quyền sử dụng.",
                isTransient: false),
            HttpStatusCode.InternalServerError or HttpStatusCode.BadGateway
                or HttpStatusCode.ServiceUnavailable or HttpStatusCode.GatewayTimeout => new AiProviderException(
                    502,
                    "Dịch vụ AI chưa xử lý được yêu cầu. Vui lòng thử lại sau.",
                    isTransient: true),
            _ => new AiProviderException(
                502,
                "Dịch vụ AI chưa xử lý được yêu cầu. Vui lòng thử lại sau.",
                isTransient: false)
        };
    }
}
