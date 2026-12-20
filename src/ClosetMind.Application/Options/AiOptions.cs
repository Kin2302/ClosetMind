namespace ClosetMind.Application.Options;

public sealed class GroqOptions
{
    public string ApiKey { get; init; } = "";
    public string ApiKeys { get; init; } = "";
    public string Model { get; init; } = "openai/gpt-oss-20b";
    public string? FastModel { get; init; }
    public string? CritiqueModel { get; init; }
    public string[] FallbackModels { get; init; } = [];
    public int TimeoutSeconds { get; init; } = 60;
}

public sealed class GeminiOptions
{
    public string ApiKey { get; init; } = "";
    public string ApiKeys { get; init; } = "";
    public string Model { get; init; } = "gemini-3.5-flash-lite";
    public string? FastModel { get; init; }
    public string? CritiqueModel { get; init; }
    public string? SearchModel { get; init; }
    public string[] FallbackModels { get; init; } = [];
    public int TimeoutSeconds { get; init; } = 60;
}

public sealed class OpenAiCompatibleOptions
{
    public string EndpointUrl { get; init; } = "";
    public string ApiKey { get; init; } = "";
    public string ApiKeys { get; init; } = "";
    public string Model { get; init; } = "";
    public string? FastModel { get; init; }
    public string? CritiqueModel { get; init; }
    public int TimeoutSeconds { get; init; } = 30;
    public bool StrictJsonSchema { get; init; }
    public bool UseJsonObjectMode { get; init; }
}

public sealed class LlmOptions
{
    public string[] ProviderOrder { get; set; } = ["gemini", "groq"];
    public string[] CritiqueProviderOrder { get; init; } = [];
    public bool EnableSecondPassReview { get; init; } = true;
    public int TimeoutSeconds { get; init; } = 60;
}

public sealed class RecognitionOptions
{
    public string[] ProviderOrder { get; set; } = [];
    public string GroqModel { get; init; } = "qwen/qwen3.8-27b";
    public int GroqMaxCompletionTokens { get; init; } = 1024;
    public int TimeoutSeconds { get; init; } = 110;
    public int ProviderTimeoutSeconds { get; init; } = 55;
}

public sealed class WeatherOptions
{
    public int CacheTtlMinutes { get; init; } = 120;
    public int TimeoutSeconds { get; init; } = 12;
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

public sealed class OmniTryOptions
{
    public string EndpointUrl { get; init; } = "";
    public string Secret { get; init; } = "";
    public int TimeoutSeconds { get; init; } = 180;
}

public sealed class CloudinaryOptions
{
    public string CloudName { get; init; } = "";
    public string ApiKey { get; init; } = "";
    public string ApiSecret { get; init; } = "";
    public int MaxUploadBytes { get; init; } = 5 * 1024 * 1024;
    public string UploadTransformation { get; init; } = "c_limit,w_1600,h_1600,q_auto:good";
    public string UploadPreset { get; init; } = "";
}

public sealed class FashionAiOptions
{
    public string BaseUrl { get; init; } = "http://127.0.0.1:8100";
    public string ApiKey { get; init; } = "";
    public int TimeoutSeconds { get; init; } = 30;
}
