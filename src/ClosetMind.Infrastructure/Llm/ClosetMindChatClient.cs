using System.Runtime.CompilerServices;
using ClosetMind.Application.Abstractions;
using Microsoft.Extensions.AI;

namespace ClosetMind.Infrastructure.Llm;

/// <summary>
/// Adapts ClosetMind's resilient ILlmChatOrchestrator (Groq <-> Gemini fallback + telemetry)
/// to Microsoft.Extensions.AI.IChatClient.
/// </summary>
public sealed class ClosetMindChatClient(ILlmChatOrchestrator orchestrator) : IChatClient
{
    public async Task<ChatResponse> GetResponseAsync(
        IEnumerable<ChatMessage> messages,
        ChatOptions? options = null,
        CancellationToken cancellationToken = default)
    {
        var systemParts = new List<string>();
        var userParts = new List<string>();

        foreach (var message in messages)
        {
            var text = message.Text;
            if (string.IsNullOrWhiteSpace(text)) continue;

            if (message.Role == ChatRole.System)
                systemParts.Add(text);
            else if (message.Role == ChatRole.User)
                userParts.Add(text);
        }

        var systemPrompt = string.Join("\n\n", systemParts);
        var userContent = string.Join("\n\n", userParts);

        var props = options?.AdditionalProperties;
        var schemaName = props is not null && props.TryGetValue("schemaName", out var sn) && sn is string snStr && !string.IsNullOrWhiteSpace(snStr)
            ? snStr
            : "agent_json";
        var jsonSchema = props is not null && props.TryGetValue("jsonSchema", out var js) && js is not null
            ? js
            : new { type = "object" };
        var maxOutputTokens = props is not null && props.TryGetValue("maxOutputTokens", out var mot) && mot is int motInt && motInt > 0
            ? motInt
            : options?.MaxOutputTokens ?? 2048;
        var maxResponseBytes = props is not null && props.TryGetValue("maxResponseBytes", out var mrb) && mrb is int mrbInt && mrbInt > 0
            ? mrbInt
            : 256 * 1024;
        var reasoningEffort = props is not null && props.TryGetValue("reasoningEffort", out var re) && re is LlmReasoningEffort effort
            ? effort
            : LlmReasoningEffort.Low;
        var taskRole = props is not null && props.TryGetValue("taskRole", out var tr) && tr is LlmTaskRole role
            ? role
            : LlmTaskRole.Primary;

        var rawJson = await orchestrator.CompleteJsonAsync(
            new LlmJsonRequest(schemaName, systemPrompt, userContent, jsonSchema, maxOutputTokens, maxResponseBytes, reasoningEffort, taskRole),
            cancellationToken);

        return new ChatResponse(new ChatMessage(ChatRole.Assistant, rawJson));
    }

    public async IAsyncEnumerable<ChatResponseUpdate> GetStreamingResponseAsync(
        IEnumerable<ChatMessage> messages,
        ChatOptions? options = null,
        [EnumeratorCancellation] CancellationToken cancellationToken = default)
    {
        var response = await GetResponseAsync(messages, options, cancellationToken);
        yield return new ChatResponseUpdate(ChatRole.Assistant, response.Text);
    }

    public object? GetService(Type serviceType, object? serviceKey = null) =>
        serviceKey is null && serviceType == typeof(IChatClient) ? this : null;

    public void Dispose()
    {
    }
}
