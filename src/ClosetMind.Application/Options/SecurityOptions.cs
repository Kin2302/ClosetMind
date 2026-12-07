namespace ClosetMind.Application.Options;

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
    public int StandardPerMinute { get; init; } = 12;
    public int TryOnPerMinute { get; init; } = 2;
    public int AdminPerMinute { get; init; } = 30;
    public int StandardDailyPerUser { get; init; } = 100;
    public int TryOnDailyPerUser { get; init; } = 15;
    public int TryOnDailyGlobal { get; init; } = 80;
    public int TryOnMaxConcurrent { get; init; } = 2;
}

public sealed class AdminOptions
{
    public string[] AllowedEmails { get; init; } = [];
    public string[] AllowedUids { get; init; } = [];
}

public sealed class ApiCorsOptions
{
    public string[] AllowedOrigins { get; init; } = [];
}
