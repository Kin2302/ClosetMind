using ClosetMind.Application.Exceptions;
using Microsoft.AspNetCore.Diagnostics;
using Microsoft.AspNetCore.Mvc;

namespace ClosetMind.Api.Middleware;

public sealed class ApiExceptionHandler(IProblemDetailsService problems) : IExceptionHandler
{
    public async ValueTask<bool> TryHandleAsync(HttpContext context, Exception error, CancellationToken ct)
    {
        if (context.RequestAborted.IsCancellationRequested)
        {
            context.Response.StatusCode = 499;
            return true;
        }

        var (status, message) = error switch
        {
            BadHttpRequestException request => (request.StatusCode, request.StatusCode == 413
                ? "Request vượt giới hạn dung lượng cho phép."
                : "Request không hợp lệ."),
            AiProviderException provider => (provider.StatusCode, provider.Message),
            OperationCanceledException => (504, "AI đã quá thời gian chờ. Bạn có thể chủ động thử lại."),
            HttpRequestException => (502, "Không kết nối được dịch vụ AI. Vui lòng thử lại sau."),
            _ => (500, "Không xử lý được yêu cầu. Vui lòng thử lại sau.")
        };
        context.Response.StatusCode = status;
        return await problems.TryWriteAsync(new ProblemDetailsContext
        {
            HttpContext = context,
            ProblemDetails = new ProblemDetails { Status = status, Title = message }
        });
    }
}
