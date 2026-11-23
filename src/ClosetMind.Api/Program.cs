using System.Globalization;
using System.Text;
using System.Threading.RateLimiting;
using ClosetMind.Api.Models;
using ClosetMind.Api.Services;
using Microsoft.AspNetCore.Authentication.JwtBearer;
using Microsoft.AspNetCore.Cors.Infrastructure;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Extensions.Options;
using Microsoft.IdentityModel.Tokens;

namespace ClosetMind.Api;

public partial class Program
{
    public static void Main(string[] args)
    {
        var builder = WebApplication.CreateBuilder(args);
        builder.Services.AddControllers();
        builder.Services.AddProblemDetails();
        builder.Services.AddExceptionHandler<ApiExceptionHandler>();
        builder.Services.AddSingleton(TimeProvider.System);

        builder.Services.AddOptions<AuthOptions>().BindConfiguration("Auth")
            .Validate(v => v.Enabled || !builder.Environment.IsProduction(), "Auth:Enabled cannot be false in Production.")
            .Validate(v => !v.Enabled || !string.IsNullOrWhiteSpace(v.FirebaseProjectId), "Auth:FirebaseProjectId is required when Auth:Enabled is true.")
            .ValidateOnStart();
        builder.Services.AddOptions<ConfirmationTokenOptions>().BindConfiguration("ConfirmationToken")
            .Validate(v => v.TtlMinutes is >= 1 and <= 1440, "ConfirmationToken:TtlMinutes must be 1–1440.")
            .Validate(v => string.IsNullOrEmpty(v.Secret) || Encoding.UTF8.GetByteCount(v.Secret) >= 32, "ConfirmationToken:Secret must be at least 32 bytes.")
            .Validate(v => !builder.Environment.IsProduction() || Encoding.UTF8.GetByteCount(v.Secret) >= 32, "ConfirmationToken:Secret is required in Production.")
            .ValidateOnStart();
        builder.Services.AddOptions<RateLimitOptions>().BindConfiguration("RateLimit")
            .Validate(v => v.StandardPerMinute is >= 1 and <= 10000, "RateLimit:StandardPerMinute must be 1–10000.")
            .Validate(v => v.TryOnPerMinute is >= 1 and <= 1000, "RateLimit:TryOnPerMinute must be 1–1000.")
            .ValidateOnStart();
        builder.Services.AddOptions<ApiCorsOptions>().BindConfiguration("Cors")
            .Validate(v => v.AllowedOrigins.All(o => Uri.TryCreate(o, UriKind.Absolute, out var uri) && uri.Scheme is "http" or "https"), "Cors:AllowedOrigins must contain valid http/https origins.")
            .ValidateOnStart();

        builder.Services.AddAuthentication(JwtBearerDefaults.AuthenticationScheme).AddJwtBearer();
        builder.Services.AddOptions<JwtBearerOptions>(JwtBearerDefaults.AuthenticationScheme)
            .Configure<IOptions<AuthOptions>>((options, authOptions) =>
            {
                if (!authOptions.Value.Enabled) return;
                var projectId = authOptions.Value.FirebaseProjectId;
                var issuer = $"https://securetoken.google.com/{projectId}";
                options.Authority = issuer;
                options.TokenValidationParameters = new TokenValidationParameters
                {
                    ValidateIssuer = true,
                    ValidIssuer = issuer,
                    ValidateAudience = true,
                    ValidAudience = projectId,
                    ValidateLifetime = true,
                    RequireExpirationTime = true,
                    ValidateIssuerSigningKey = true,
                    ClockSkew = TimeSpan.FromMinutes(1)
                };
                options.Events = new JwtBearerEvents
                {
                    OnTokenValidated = context =>
                    {
                        if (string.IsNullOrWhiteSpace(UserIdentity.GetUid(context.Principal)))
                            context.Fail("Token is missing user identifier.");
                        return Task.CompletedTask;
                    }
                };
            });
        builder.Services.AddAuthorization();

        builder.Services.AddRateLimiter(options =>
        {
            options.RejectionStatusCode = StatusCodes.Status429TooManyRequests;
            options.OnRejected = async (context, ct) =>
            {
                if (context.Lease.TryGetMetadata(MetadataName.RetryAfter, out var retryAfter))
                    context.HttpContext.Response.Headers.RetryAfter =
                        Math.Max(1, (int)Math.Ceiling(retryAfter.TotalSeconds)).ToString(CultureInfo.InvariantCulture);
                var problems = context.HttpContext.RequestServices.GetRequiredService<IProblemDetailsService>();
                context.HttpContext.Response.StatusCode = StatusCodes.Status429TooManyRequests;
                await problems.TryWriteAsync(new ProblemDetailsContext
                {
                    HttpContext = context.HttpContext,
                    ProblemDetails = new ProblemDetails
                    {
                        Status = StatusCodes.Status429TooManyRequests,
                        Title = "Bạn thao tác hơi nhanh. Vui lòng thử lại sau ít giây."
                    }
                });
            };
            static string PartitionKey(HttpContext http) =>
                UserIdentity.GetUid(http.User) is { } uid
                    ? $"uid:{uid}"
                    : $"ip:{http.Connection.RemoteIpAddress?.ToString() ?? "unknown"}";
            options.AddPolicy("ai-standard", http =>
            {
                var limit = http.RequestServices.GetRequiredService<IOptions<RateLimitOptions>>().Value.StandardPerMinute;
                return RateLimitPartition.GetFixedWindowLimiter(
                    PartitionKey(http), _ => new FixedWindowRateLimiterOptions
                    {
                        PermitLimit = limit,
                        Window = TimeSpan.FromMinutes(1),
                        QueueLimit = 0
                    });
            });
            options.AddPolicy("ai-tryon", http =>
            {
                var limit = http.RequestServices.GetRequiredService<IOptions<RateLimitOptions>>().Value.TryOnPerMinute;
                return RateLimitPartition.GetFixedWindowLimiter(
                    PartitionKey(http), _ => new FixedWindowRateLimiterOptions
                    {
                        PermitLimit = limit,
                        Window = TimeSpan.FromMinutes(1),
                        QueueLimit = 0
                    });
            });
        });

        builder.Services.AddCors();
        builder.Services.AddOptions<CorsOptions>()
            .Configure<IOptions<ApiCorsOptions>>((corsOptions, settings) =>
            {
                corsOptions.AddDefaultPolicy(policy =>
                {
                    if (settings.Value.AllowedOrigins.Length > 0)
                        policy.WithOrigins(settings.Value.AllowedOrigins)
                            .AllowAnyHeader()
                            .WithMethods("GET", "POST", "DELETE", "OPTIONS");
                });
            });

        builder.Services.AddOptions<GroqOptions>().BindConfiguration("Groq")
            .Validate(value => value.TimeoutSeconds is >= 1 and <= 300, "Groq timeout must be 1–300 seconds.")
            .Validate(value => !string.IsNullOrWhiteSpace(value.Model), "Groq model is required.").ValidateOnStart();
        builder.Services.AddHttpClient("Groq", client => client.Timeout = Timeout.InfiniteTimeSpan);
        builder.Services.AddTransient<GroqOutfitService>();
        builder.Services.AddTransient<OutfitPreferenceService>();
        builder.Services.AddOptions<GeminiOptions>().BindConfiguration("Gemini")
            .Validate(value => !string.IsNullOrWhiteSpace(value.Model), "Gemini model is required.").ValidateOnStart();
        builder.Services.AddOptions<RecognitionOptions>().BindConfiguration("Recognition")
            .Validate(value => value.TimeoutSeconds is >= 1 and <= 110, "Recognition timeout must be 1–110 seconds.")
            .Validate(value => value.ProviderTimeoutSeconds is >= 1 and <= 55, "Recognition provider timeout must be 1–55 seconds.")
            .Validate(value => !string.IsNullOrWhiteSpace(value.GroqModel), "Recognition Groq model is required.").ValidateOnStart();
        builder.Services.AddHttpClient("Recognition", client => client.Timeout = Timeout.InfiniteTimeSpan)
            .ConfigurePrimaryHttpMessageHandler(() => new HttpClientHandler { AllowAutoRedirect = false });
        builder.Services.AddTransient<GarmentRecognitionService>();
        builder.Services.AddOptions<FashnOptions>().BindConfiguration("Fashn")
            .Validate(value => value.TimeoutSeconds is >= 1 and <= 300, "Fashn timeout must be 1–300 seconds.").ValidateOnStart();
        builder.Services.AddOptions<TryOnOptions>().BindConfiguration("TryOn")
            .Validate(v => v.TimeoutSeconds is >= 1 and <= 300, "TryOn timeout must be 1–300 seconds.")
            .Validate(v => v.CacheTtlMinutes is >= 1 and <= 1440, "TryOn cache TTL must be 1–1440 minutes.")
            .Validate(v => v.CacheSizeLimitMb is >= 8 and <= 512, "TryOn cache size limit must be 8–512 MB.")
            .Validate(v => v.ProviderOrder.Length > 0 && v.ProviderOrder.All(p => p is "modal" or "fal" or "huggingface"), "TryOn provider order contains unsupported provider.")
            .ValidateOnStart();
        builder.Services.AddOptions<ModalTryOnOptions>().BindConfiguration("Modal")
            .Validate(v => v.TimeoutSeconds is >= 1 and <= 300, "Modal timeout must be 1–300 seconds.")
            .Validate(v => string.IsNullOrEmpty(v.EndpointUrl) || (Uri.TryCreate(v.EndpointUrl, UriKind.Absolute, out var uri) && uri.Scheme == "https" && string.IsNullOrEmpty(uri.UserInfo)), "Modal:EndpointUrl must be a valid HTTPS URL.")
            .ValidateOnStart();
        builder.Services.AddOptions<FalTryOnOptions>().BindConfiguration("Fal")
            .Validate(v => v.TimeoutSeconds is >= 1 and <= 300, "Fal timeout must be 1–300 seconds.")
            .Validate(v => string.IsNullOrEmpty(v.EndpointUrl) || (Uri.TryCreate(v.EndpointUrl, UriKind.Absolute, out var uri) && uri.Scheme == "https" && string.IsNullOrEmpty(uri.UserInfo)), "Fal:EndpointUrl must be a valid HTTPS URL.")
            .ValidateOnStart();
        builder.Services.AddOptions<CloudinaryOptions>().BindConfiguration("Cloudinary")
            .Validate(v => v.MaxUploadBytes is >= 65536 and <= 20 * 1024 * 1024, "Cloudinary:MaxUploadBytes must be 64 KB – 20 MB.")
            .ValidateOnStart();

        builder.Services.AddMemoryCache();
        builder.Services.AddOptions<Microsoft.Extensions.Caching.Memory.MemoryCacheOptions>()
            .Configure<IOptions<TryOnOptions>>((cacheOpts, tryOnOpts) =>
                cacheOpts.SizeLimit = (long)tryOnOpts.Value.CacheSizeLimitMb * 1024 * 1024);

        builder.Services.AddHttpClient("Fashn", client => client.Timeout = Timeout.InfiniteTimeSpan)
            .ConfigurePrimaryHttpMessageHandler(() => new HttpClientHandler { AllowAutoRedirect = false });
        builder.Services.AddHttpClient("Modal", client => client.Timeout = Timeout.InfiniteTimeSpan)
            .ConfigurePrimaryHttpMessageHandler(() => new HttpClientHandler { AllowAutoRedirect = false });
        builder.Services.AddHttpClient("Fal", client => client.Timeout = Timeout.InfiniteTimeSpan)
            .ConfigurePrimaryHttpMessageHandler(() => new HttpClientHandler { AllowAutoRedirect = false });
        builder.Services.AddHttpClient("Cloudinary", client => client.Timeout = TimeSpan.FromSeconds(15))
            .ConfigurePrimaryHttpMessageHandler(() => new HttpClientHandler { AllowAutoRedirect = false });

        builder.Services.AddTransient<ITryOnProvider, ModalTryOnProvider>();
        builder.Services.AddTransient<ITryOnProvider, FalTryOnProvider>();
        builder.Services.AddTransient<ITryOnProvider, HuggingFaceTryOnProvider>();
        builder.Services.AddTransient<TryOnService>();
        builder.Services.AddTransient<CloudinaryMediaService>();

        var app = builder.Build();
        var auth = app.Services.GetRequiredService<IOptions<AuthOptions>>().Value;
        app.UseExceptionHandler();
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
