using System.Globalization;
using System.Text;
using System.Text.Json;
using System.Threading.RateLimiting;
using ClosetMind.Api.Security;
using ClosetMind.Application.Options;
using ClosetMind.Application.Services;
using Microsoft.AspNetCore.Authentication.JwtBearer;
using Microsoft.AspNetCore.Cors.Infrastructure;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Extensions.Options;
using Microsoft.IdentityModel.Tokens;

namespace ClosetMind.Api.Extensions;

public static class ApiServiceExtensions
{
    public static IServiceCollection AddApiSecurity(
        this IServiceCollection services,
        IHostEnvironment environment)
    {
        services.AddOptions<AuthOptions>().BindConfiguration("Auth")
            .Validate(v => v.Enabled || environment.IsDevelopment() || environment.IsEnvironment("Testing"), "Auth:Enabled cannot be false outside Development.")
            .Validate(v => !v.Enabled || !string.IsNullOrWhiteSpace(v.FirebaseProjectId), "Auth:FirebaseProjectId is required when Auth:Enabled is true.")
            .ValidateOnStart();

        services.AddOptions<ConfirmationTokenOptions>().BindConfiguration("ConfirmationToken")
            .Validate(v => v.TtlMinutes is >= 1 and <= 1440, "ConfirmationToken:TtlMinutes must be 1–1440.")
            .Validate(v => string.IsNullOrEmpty(v.Secret) || Encoding.UTF8.GetByteCount(v.Secret) >= 32, "ConfirmationToken:Secret must be at least 32 bytes.")
            .Validate(v => environment.IsDevelopment() || environment.IsEnvironment("Testing") || Encoding.UTF8.GetByteCount(v.Secret) >= 32, "ConfirmationToken:Secret is required outside Development.")
            .ValidateOnStart();

        services.AddOptions<AdminOptions>().BindConfiguration("Admin")
            .Validate(v => v.AllowedEmails.Length <= 50 && v.AllowedUids.Length <= 50, "Admin allowlists cannot exceed 50 entries.")
            .Validate(v => v.AllowedEmails.All(e => !string.IsNullOrWhiteSpace(e) && e.Contains('@')), "Admin:AllowedEmails contains invalid email.")
            .Validate(v => v.AllowedUids.All(u => !string.IsNullOrWhiteSpace(u)), "Admin:AllowedUids contains blank uid.")
            .ValidateOnStart();

        services.AddAuthentication(JwtBearerDefaults.AuthenticationScheme).AddJwtBearer();
        services.AddOptions<JwtBearerOptions>(JwtBearerDefaults.AuthenticationScheme)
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
                        {
                            context.Fail("Token is missing user identifier.");
                            return Task.CompletedTask;
                        }

                        var firebaseClaim = context.Principal?.FindFirst("firebase")?.Value;
                        if (!string.IsNullOrWhiteSpace(firebaseClaim))
                        {
                            try
                            {
                                using var doc = JsonDocument.Parse(firebaseClaim);
                                if (doc.RootElement.TryGetProperty("sign_in_provider", out var provider) &&
                                    string.Equals(provider.GetString(), "anonymous", StringComparison.OrdinalIgnoreCase))
                                {
                                    context.Fail("Anonymous authentication is not permitted.");
                                    return Task.CompletedTask;
                                }
                            }
                            catch (JsonException)
                            {
                                context.Fail("Invalid firebase token claim.");
                                return Task.CompletedTask;
                            }
                        }

                        return Task.CompletedTask;
                    }
                };
            });
        services.AddAuthorization();

        return services;
    }

    public static IServiceCollection AddApiRateLimiting(this IServiceCollection services)
    {
        services.AddOptions<RateLimitOptions>().BindConfiguration("RateLimit")
            .Validate(v => v.StandardPerMinute is >= 1 and <= 10000, "RateLimit:StandardPerMinute must be 1–10000.")
            .Validate(v => v.TryOnPerMinute is >= 1 and <= 1000, "RateLimit:TryOnPerMinute must be 1–1000.")
            .Validate(v => v.AdminPerMinute is >= 1 and <= 1000, "RateLimit:AdminPerMinute must be 1–1000.")
            .Validate(v => v.StandardDailyPerUser is >= 1 and <= 100000, "RateLimit:StandardDailyPerUser must be 1–100000.")
            .Validate(v => v.TryOnDailyPerUser is >= 1 and <= 100000, "RateLimit:TryOnDailyPerUser must be 1–100000.")
            .Validate(v => v.TryOnDailyGlobal is >= 1 and <= 100000, "RateLimit:TryOnDailyGlobal must be 1–100000.")
            .Validate(v => v.TryOnMaxConcurrent is >= 1 and <= 20, "RateLimit:TryOnMaxConcurrent must be 1–20.")
            .ValidateOnStart();

        services.AddRateLimiter(options =>
        {
            options.RejectionStatusCode = StatusCodes.Status429TooManyRequests;
            options.OnRejected = async (context, _) =>
            {
                context.HttpContext.RequestServices.GetService<SystemTelemetryTracker>()?.RecordRateLimitRejected();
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

            options.AddPolicy("admin-read", http =>
            {
                var limit = http.RequestServices.GetRequiredService<IOptions<RateLimitOptions>>().Value.AdminPerMinute;
                return RateLimitPartition.GetFixedWindowLimiter(
                    PartitionKey(http), _ => new FixedWindowRateLimiterOptions
                    {
                        PermitLimit = limit,
                        Window = TimeSpan.FromMinutes(1),
                        QueueLimit = 0
                    });
            });
        });

        return services;
    }

    public static IServiceCollection AddApiCors(this IServiceCollection services, IHostEnvironment environment)
    {
        services.AddOptions<ApiCorsOptions>().BindConfiguration("Cors")
            .Validate(
                v => v.AllowedOrigins.All(o =>
                    Uri.TryCreate(o, UriKind.Absolute, out var uri) &&
                    (environment.IsProduction()
                        ? uri.Scheme == "https" || (uri.Scheme == "http" && uri.IsLoopback)
                        : uri.Scheme is "http" or "https")),
                environment.IsProduction()
                    ? "Cors:AllowedOrigins must contain valid https (or loopback http) origins in Production."
                    : "Cors:AllowedOrigins must contain valid http/https origins.")
            .ValidateOnStart();

        services.AddCors();
        services.AddOptions<CorsOptions>()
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

        return services;
    }
}
