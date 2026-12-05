using System.Security.Claims;

namespace ClosetMind.Api.Security;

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
