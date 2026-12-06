using System.Security.Claims;
using ClosetMind.Application.Options;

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

    public static string? GetEmail(ClaimsPrincipal? user)
    {
        if (user?.Identity?.IsAuthenticated != true) return null;
        var email = user.FindFirst("email")?.Value
            ?? user.FindFirst(ClaimTypes.Email)?.Value;
        return string.IsNullOrWhiteSpace(email) ? null : email.Trim();
    }

    public static bool IsEmailVerified(ClaimsPrincipal? user)
    {
        if (user?.Identity?.IsAuthenticated != true) return false;
        var verified = user.FindFirst("email_verified")?.Value;
        return string.Equals(verified?.Trim(), "true", StringComparison.OrdinalIgnoreCase);
    }

    public static bool IsAdmin(ClaimsPrincipal? user, AdminOptions options)
    {
        if (user?.Identity?.IsAuthenticated != true) return false;
        if (options.AllowedUids.Length == 0 && options.AllowedEmails.Length == 0) return false;

        var uid = GetUid(user);
        if (!string.IsNullOrWhiteSpace(uid) &&
            options.AllowedUids.Any(allowed => string.Equals(allowed.Trim(), uid, StringComparison.Ordinal)))
        {
            return true;
        }

        if (!IsEmailVerified(user)) return false;

        var email = GetEmail(user);
        return !string.IsNullOrWhiteSpace(email) &&
               options.AllowedEmails.Any(allowed => string.Equals(allowed.Trim(), email, StringComparison.OrdinalIgnoreCase));
    }
}
