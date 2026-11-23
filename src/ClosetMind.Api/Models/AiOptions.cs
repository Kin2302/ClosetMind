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

public sealed class TryOnOptions
{
    public string[] ProviderOrder { get; init; } = ["modal", "fal", "huggingface"];
    public int CacheTtlMinutes { get; init; } = 30;
    public int CacheSizeLimitMb { get; init; } = 64;
    public int TimeoutSeconds { get; init; } = 300;
}

public sealed class ModalTryOnOptions
{
    public string EndpointUrl { get; init; } = "";
    public string Secret { get; init; } = "";
    public int TimeoutSeconds { get; init; } = 180;
}

public sealed class FalTryOnOptions
{
    public string ApiKey { get; init; } = "";
    public string EndpointUrl { get; init; } = "https://fal.run/fal-ai/fashn/tryon/v1.5";
    public int TimeoutSeconds { get; init; } = 120;
}
