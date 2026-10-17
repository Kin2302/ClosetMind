namespace ClosetMind.Api.Models;

public sealed class GroqOptions
{
    public string ApiKey { get; init; } = "";
    public string Model { get; init; } = "openai/gpt-oss-20b";
    public int TimeoutSeconds { get; init; } = 60;
}

public sealed class FashnOptions
{
    public string Token { get; init; } = "";
    public int TimeoutSeconds { get; init; } = 300;
}
