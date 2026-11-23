using System.Security.Claims;

namespace ClosetMind.Api.Models;

public sealed class AuthOptions
{
    public bool Enabled { get; init; } = true;
    public string FirebaseProjectId { get; init; } = "";
}

public sealed class ConfirmationTokenOptions
{
    public string Secret { get; init; } = "";
    public int TtlMinutes { get; init; } = 60;
}

public sealed class RateLimitOptions
{
    public int StandardPerMinute { get; init; } = 30;
    public int TryOnPerMinute { get; init; } = 6;
}

public sealed class ApiCorsOptions
{
    public string[] AllowedOrigins { get; init; } = [];
}

public static class UserIdentity
{
    public static string? GetUid(ClaimsPrincipal? user)
    {
        if (user?.Identity?.IsAuthenticated != true) return null;
        var uid = user.FindFirst("user_id")?.Value
            ?? user.FindFirst(ClaimTypes.NameIdentifier)?.Value
            ?? user.FindFirst("sub")?.Value;
        return string.IsNullOrWhiteSpace(uid) ? null : uid.Trim();
    }
}
