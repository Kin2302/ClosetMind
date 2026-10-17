using ClosetMind.Api.Models;
using ClosetMind.Api.Services;

namespace ClosetMind.Api;

public partial class Program
{
    public static void Main(string[] args)
    {
        var builder = WebApplication.CreateBuilder(args);
        builder.Services.AddControllers();
        builder.Services.AddProblemDetails();
        builder.Services.AddExceptionHandler<ApiExceptionHandler>();
        builder.Services.AddOptions<GroqOptions>().BindConfiguration("Groq")
            .Validate(value => value.TimeoutSeconds is >= 1 and <= 300, "Groq timeout must be 1–300 seconds.")
            .Validate(value => !string.IsNullOrWhiteSpace(value.Model), "Groq model is required.").ValidateOnStart();
        builder.Services.AddHttpClient("Groq", client => client.Timeout = Timeout.InfiniteTimeSpan);
        builder.Services.AddTransient<GroqOutfitService>();
        builder.Services.AddOptions<FashnOptions>().BindConfiguration("Fashn")
            .Validate(value => value.TimeoutSeconds is >= 1 and <= 300, "Fashn timeout must be 1–300 seconds.").ValidateOnStart();
        builder.Services.AddHttpClient("Fashn", client => client.Timeout = Timeout.InfiniteTimeSpan)
            .ConfigurePrimaryHttpMessageHandler(() => new HttpClientHandler { AllowAutoRedirect = false });
        builder.Services.AddTransient<FashnTryOnService>();
        var app = builder.Build();
        app.UseExceptionHandler();
        app.MapControllers();
        app.Run();
    }
}
