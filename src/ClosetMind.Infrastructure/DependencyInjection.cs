using ClosetMind.Application.Abstractions;
using ClosetMind.Application.Options;
using ClosetMind.Infrastructure.FashionAi;
using ClosetMind.Infrastructure.Llm;
using ClosetMind.Infrastructure.Media;
using ClosetMind.Infrastructure.Recognition;
using ClosetMind.Infrastructure.Travel;
using ClosetMind.Infrastructure.TryOn;
using ClosetMind.Infrastructure.Weather;
using Microsoft.Extensions.AI;
using Microsoft.Extensions.Caching.Memory;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Options;

namespace ClosetMind.Infrastructure;

public static class DependencyInjection
{
    public static IServiceCollection AddClosetMindInfrastructure(
        this IServiceCollection services,
        IConfiguration configuration)
    {
        services.AddOptions<GroqOptions>().BindConfiguration("Groq")
            .Validate(value => value.TimeoutSeconds is >= 1 and <= 300, "Groq timeout must be 1–300 seconds.")
            .Validate(value => !string.IsNullOrWhiteSpace(value.Model), "Groq model is required.")
            .ValidateOnStart();

        services.AddOptions<GeminiOptions>().BindConfiguration("Gemini")
            .Validate(value => value.TimeoutSeconds is >= 1 and <= 300, "Gemini timeout must be 1–300 seconds.")
            .Validate(value => !string.IsNullOrWhiteSpace(value.Model), "Gemini model is required.")
            .ValidateOnStart();

        services.AddOptions<OpenAiCompatibleOptions>().BindConfiguration("OpenAiCompat")
            .Validate(value => value.TimeoutSeconds is >= 1 and <= 300, "OpenAiCompat timeout must be 1–300 seconds.")
            .Validate(value => string.IsNullOrWhiteSpace(value.EndpointUrl) || IsValidHttpsUrl(value.EndpointUrl), "OpenAiCompat:EndpointUrl must be a valid HTTPS URL.")
            .ValidateOnStart();

        services.AddOptions<LlmOptions>().BindConfiguration("Llm")
            .Validate(value => value.TimeoutSeconds is >= 1 and <= 300, "Llm timeout must be 1–300 seconds.")
            .Validate(value => value.ProviderOrder.Length > 0 && value.ProviderOrder.All(p => p is "groq" or "gemini" or "openaicompat"), "Llm provider order contains unsupported provider.")
            .Validate(value => value.CritiqueProviderOrder.All(p => p is "groq" or "gemini" or "openaicompat"), "Llm critique provider order contains unsupported provider.")
            .ValidateOnStart();

        services.AddOptions<WeatherOptions>().BindConfiguration("Weather")
            .Validate(v => v.CacheTtlMinutes is >= 1 and <= 180, "Weather:CacheTtlMinutes must be 1–180.")
            .Validate(v => v.TimeoutSeconds is >= 1 and <= 30, "Weather:TimeoutSeconds must be 1–30.")
            .ValidateOnStart();

        services.PostConfigure<RecognitionOptions>(options =>
        {
            if (options.ProviderOrder.Length == 0)
                options.ProviderOrder = ["gemini", "groq"];
        });
        services.AddOptions<RecognitionOptions>().BindConfiguration("Recognition")
            .Validate(value => value.ProviderOrder.Length > 0 && value.ProviderOrder.All(p => p is "gemini" or "groq"), "Recognition provider order contains unsupported provider.")
            .Validate(value => value.GroqMaxCompletionTokens is >= 256 and <= 2048, "Recognition Groq max completion tokens must be 256–2048.")
            .Validate(value => value.TimeoutSeconds is >= 1 and <= 110, "Recognition timeout must be 1–110 seconds.")
            .Validate(value => value.ProviderTimeoutSeconds is >= 1 and <= 55, "Recognition provider timeout must be 1–55 seconds.")
            .Validate(value => !string.IsNullOrWhiteSpace(value.GroqModel), "Recognition Groq model is required.")
            .ValidateOnStart();

        services.AddOptions<FashnOptions>().BindConfiguration("Fashn")
            .Validate(value => value.TimeoutSeconds is >= 1 and <= 300, "Fashn timeout must be 1–300 seconds.")
            .ValidateOnStart();

        services.AddOptions<TryOnOptions>().BindConfiguration("TryOn")
            .Validate(v => v.TimeoutSeconds is >= 1 and <= 300, "TryOn timeout must be 1–300 seconds.")
            .Validate(v => v.CacheTtlMinutes is >= 1 and <= 1440, "TryOn cache TTL must be 1–1440 minutes.")
            .Validate(v => v.CacheSizeLimitMb is >= 8 and <= 512, "TryOn cache size limit must be 8–512 MB.")
            .Validate(v => v.ProviderOrder.Length > 0 && v.ProviderOrder.All(p => p is "modal" or "fal" or "huggingface"), "TryOn provider order contains unsupported provider.")
            .ValidateOnStart();

        services.AddOptions<ModalTryOnOptions>().BindConfiguration("Modal")
            .Validate(v => v.TimeoutSeconds is >= 1 and <= 300, "Modal timeout must be 1–300 seconds.")
            .Validate(v => string.IsNullOrEmpty(v.EndpointUrl) || IsValidHttpsUrl(v.EndpointUrl), "Modal:EndpointUrl must be a valid HTTPS URL.")
            .ValidateOnStart();

        services.AddOptions<FalTryOnOptions>().BindConfiguration("Fal")
            .Validate(v => v.TimeoutSeconds is >= 1 and <= 300, "Fal timeout must be 1–300 seconds.")
            .Validate(v => string.IsNullOrEmpty(v.EndpointUrl) || IsValidHttpsUrl(v.EndpointUrl), "Fal:EndpointUrl must be a valid HTTPS URL.")
            .ValidateOnStart();

        services.AddOptions<OmniTryOptions>().BindConfiguration("OmniTry")
            .Validate(v => v.TimeoutSeconds is >= 1 and <= 300, "OmniTry timeout must be 1–300 seconds.")
            .Validate(v => string.IsNullOrEmpty(v.EndpointUrl) || IsValidHttpsUrl(v.EndpointUrl), "OmniTry:EndpointUrl must be a valid HTTPS URL.")
            .ValidateOnStart();

        services.AddOptions<CloudinaryOptions>().BindConfiguration("Cloudinary")
            .Validate(v => v.MaxUploadBytes is >= 65536 and <= 20 * 1024 * 1024, "Cloudinary:MaxUploadBytes must be 64 KB – 20 MB.")
            .ValidateOnStart();

        services.AddOptions<FashionAiOptions>().BindConfiguration("FashionAi")
            .Validate(v => v.TimeoutSeconds is >= 1 and <= 120, "FashionAi:TimeoutSeconds must be 1–120.")
            .Validate(v => string.IsNullOrWhiteSpace(v.BaseUrl) || IsValidServiceUrl(v.BaseUrl), "FashionAi:BaseUrl must be HTTPS or loopback HTTP.")
            .ValidateOnStart();

        services.AddMemoryCache();
        services.AddOptions<MemoryCacheOptions>()
            .Configure<IOptions<TryOnOptions>>((cacheOpts, tryOnOpts) =>
                cacheOpts.SizeLimit = (long)tryOnOpts.Value.CacheSizeLimitMb * 1024 * 1024);

        foreach (var name in new[] { "Groq", "Gemini", "OpenAiCompat", "OpenMeteo", "MetNo", "Recognition", "Fashn", "Modal", "Fal", "OmniTry", "FashionAi" })
        {
            services.AddHttpClient(name, client =>
                {
                    client.Timeout = Timeout.InfiniteTimeSpan;
                    if (name is "OpenMeteo" or "MetNo")
                        client.DefaultRequestHeaders.UserAgent.ParseAdd("ClosetMind/2.0 (+https://github.com/closetmind)");
                })
                .ConfigurePrimaryHttpMessageHandler(() => new HttpClientHandler { AllowAutoRedirect = false });
        }

        services.AddHttpClient("Cloudinary", client => client.Timeout = TimeSpan.FromSeconds(15))
            .ConfigurePrimaryHttpMessageHandler(() => new HttpClientHandler { AllowAutoRedirect = false });

        services.AddSingleton<ApiKeyPool>();
        services.AddTransient<ILlmChatProvider, GroqLlmChatProvider>();
        services.AddTransient<ILlmChatProvider, GeminiLlmChatProvider>();
        services.AddTransient<ILlmChatProvider, OpenAiCompatibleLlmProvider>();
        services.AddTransient<ILlmChatOrchestrator, FallbackLlmChatOrchestrator>();
        services.AddTransient<IChatClient, ClosetMindChatClient>();

        services.AddTransient<IGarmentVisionProvider, GeminiGarmentVisionProvider>();
        services.AddTransient<IGarmentVisionProvider, GroqGarmentVisionProvider>();

        services.AddTransient<ITryOnProvider, ModalTryOnProvider>();
        services.AddTransient<ITryOnProvider, FalTryOnProvider>();
        services.AddTransient<ITryOnProvider, HuggingFaceTryOnProvider>();
        services.AddTransient<IOmniTryProvider, OmniTryProvider>();

        services.AddTransient<IWeatherProvider, OpenMeteoWeatherProvider>();
        services.AddTransient<IDestinationSearchProvider, DestinationSearchProvider>();
        services.AddTransient<IMediaStorageService, CloudinaryMediaService>();
        services.AddTransient<IFashionAiClient, PythonFashionAiClient>();

        return services;
    }

    private static bool IsValidHttpsUrl(string url) =>
        Uri.TryCreate(url, UriKind.Absolute, out var uri) &&
        uri.Scheme == "https" &&
        string.IsNullOrEmpty(uri.UserInfo);

    private static bool IsValidServiceUrl(string url) =>
        Uri.TryCreate(url, UriKind.Absolute, out var uri) &&
        string.IsNullOrEmpty(uri.UserInfo) &&
        (uri.Scheme == "https" || (uri.Scheme == "http" && uri.IsLoopback));
}
