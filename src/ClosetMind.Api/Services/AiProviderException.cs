using System.Net;

namespace ClosetMind.Api.Services;

// Chỉ chứa thông báo an toàn cho app; không đưa body lỗi hoặc token provider ra ngoài.
public sealed class AiProviderException(int statusCode, string message) : Exception(message)
{
    public int StatusCode { get; } = statusCode;

    public static void EnsureSuccess(HttpResponseMessage response)
    {
        if (response.IsSuccessStatusCode) return;
        // Không đọc hoặc ghi log body lỗi: provider có thể trả lại thông tin request.
        throw response.StatusCode switch
        {
            HttpStatusCode.TooManyRequests => new AiProviderException(429, "Dịch vụ AI đang giới hạn lượt dùng. Vui lòng thử lại sau."),
            HttpStatusCode.Unauthorized or HttpStatusCode.Forbidden => new AiProviderException(503, "Khóa AI chưa hợp lệ hoặc tài khoản chưa có quyền sử dụng."),
            _ => new AiProviderException(502, "Dịch vụ AI chưa xử lý được yêu cầu. Vui lòng thử lại sau.")
        };
    }
}
