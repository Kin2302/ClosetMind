using ClosetMind.Api.Extensions;
using ClosetMind.Api.Middleware;
using ClosetMind.Application;
using ClosetMind.Application.Options;
using ClosetMind.Application.Services;
using ClosetMind.Infrastructure;
using Microsoft.Extensions.Options;

namespace ClosetMind.Api;

public partial class Program
{
    public static void Main(string[] args)
    {
        var builder = WebApplication.CreateBuilder(args);
        builder.WebHost.ConfigureKestrel(options => options.AddServerHeader = false);

        builder.Services.AddControllers();
        builder.Services.AddProblemDetails();
        builder.Services.AddExceptionHandler<ApiExceptionHandler>();
        builder.Services.AddSingleton(TimeProvider.System);

        builder.Services.AddApiSecurity(builder.Environment);
        builder.Services.AddApiRateLimiting();
        builder.Services.AddApiCors(builder.Environment);
        builder.Services.AddClosetMindApplication(
            Path.Combine(builder.Environment.ContentRootPath, "FashionPlaybook.json"),
            Path.Combine(AppContext.BaseDirectory, "FashionPlaybook.json"));
        builder.Services.AddClosetMindInfrastructure(builder.Configuration);

        var app = builder.Build();
        _ = app.Services.GetRequiredService<FashionPlaybookStore>();
        var auth = app.Services.GetRequiredService<IOptions<AuthOptions>>().Value;

        app.UseExceptionHandler();
        app.Use(async (context, next) =>
        {
            context.Response.OnStarting(() =>
            {
                var headers = context.Response.Headers;
                headers.XContentTypeOptions = "nosniff";
                headers.XFrameOptions = "DENY";
                headers["Referrer-Policy"] = "no-referrer";
                if (context.Request.Path.StartsWithSegments("/api") && !headers.ContainsKey("Cache-Control"))
                    headers.CacheControl = "no-store";
                return Task.CompletedTask;
            });
            await next();
        });
        app.UseRouting();
        app.UseCors();
        if (auth.Enabled)
        {
            app.UseAuthentication();
            app.UseAuthorization();
        }
        app.UseRateLimiter();
        app.MapGet("/health", () => Results.Ok(new { status = "ok" })).AllowAnonymous().DisableRateLimiting();
        var controllers = app.MapControllers();
        if (auth.Enabled) controllers.RequireAuthorization();
        app.Run();
    }
}
