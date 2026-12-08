namespace ClosetMind.Application.Abstractions;

public enum LlmReasoningEffort
{
    Low,
    Medium,
    High
}

public enum LlmTaskRole
{
    Fast,
    Primary,
    Critique
}

public sealed record LlmJsonRequest(
    string SchemaName,
    string SystemPrompt,
    string UserContent,
    object JsonSchema,
    int MaxOutputTokens = 2048,
    int MaxResponseBytes = 256 * 1024,
    LlmReasoningEffort ReasoningEffort = LlmReasoningEffort.Low,
    LlmTaskRole TaskRole = LlmTaskRole.Primary);

public interface ILlmChatProvider
{
    string Name { get; }
    bool IsConfigured { get; }
    int TimeoutSeconds { get; }
    Task<string> CompleteJsonAsync(LlmJsonRequest request, CancellationToken ct);
}

public interface ILlmChatOrchestrator
{
    Task<string> CompleteJsonAsync(LlmJsonRequest request, CancellationToken ct);
}
