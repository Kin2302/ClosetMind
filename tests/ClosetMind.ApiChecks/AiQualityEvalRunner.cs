using System.Diagnostics;
using System.Net;
using System.Net.Http.Json;
using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;
using ClosetMind.Application.Abstractions;
using Microsoft.AspNetCore.Hosting;
using Microsoft.AspNetCore.Mvc.Testing;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.DependencyInjection;

internal static class AiQualityEvalRunner
{
    private sealed record EvalOutcome(
        EvalScenario Scenario,
        bool HardPass,
        string HardSummary,
        double JudgeAvg,
        string JudgeNote,
        int LatencyMs,
        int? UniquePackedItems);

    public static async Task<int> RunAsync(string[] args)
    {
        var filter = ReadArg(args, "--filter");
        var outPath = ReadArg(args, "--out") ?? Path.GetFullPath(Path.Combine(AppContext.BaseDirectory, "../../../../../docs/ai-eval-report.md"));

        using var app = new LiveEvalFactory();
        using var scope = app.Services.CreateScope();
        var providers = scope.ServiceProvider.GetServices<ILlmChatProvider>().Where(p => p.IsConfigured).Select(p => p.Name).ToArray();
        if (providers.Length == 0)
        {
            Console.WriteLine("Chưa phát hiện API key thật (Groq__ApiKey / Gemini__ApiKey / OpenAiCompat__ApiKey).");
            Console.WriteLine("Hãy thiết lập biến môi trường rồi chạy lại: dotnet run -c Release --project tests/ClosetMind.ApiChecks -- --eval-live");
            return 1;
        }

        Console.WriteLine($"Running Live AI Quality Eval with configured providers: {string.Join(", ", providers)}");
        var judge = scope.ServiceProvider.GetRequiredService<ILlmChatOrchestrator>();
        using var client = app.CreateClient();

        var scenarios = AiEvalScenarios.BuildAll()
            .Where(s => filter is null || s.Id.Contains(filter, StringComparison.OrdinalIgnoreCase) || s.Title.Contains(filter, StringComparison.OrdinalIgnoreCase))
            .ToArray();
        if (scenarios.Length == 0)
        {
            Console.WriteLine("No eval scenarios matched filter.");
            return 1;
        }

        var outcomes = new List<EvalOutcome>(scenarios.Length);
        foreach (var scenario in scenarios)
        {
            var payloadToSend = await PreparePayloadAsync(client, scenario);
            var sw = Stopwatch.StartNew();
            using var resp = await client.PostAsJsonAsync(scenario.Endpoint, payloadToSend);
            var rawBody = await resp.Content.ReadAsStringAsync();
            sw.Stop();

            var (hardPass, hardSummary, uniquePacked) = CheckHardRules(scenario, resp.StatusCode, rawBody);
            var (judgeAvg, judgeNote) = hardPass
                ? await JudgeAsync(judge, scenario, rawBody)
                : (0.0, $"Skipped judge due to hard fail: {hardSummary}");

            outcomes.Add(new EvalOutcome(scenario, hardPass, hardSummary, judgeAvg, judgeNote, (int)sw.ElapsedMilliseconds, uniquePacked));
            Console.WriteLine($"[{(hardPass ? "PASS" : "FAIL")}] {scenario.Id} ({scenario.Category}) | Score: {judgeAvg:0.0}/10 | {sw.ElapsedMilliseconds}ms | {hardSummary}");
            await Task.Delay(400);
        }

        WriteMarkdownReport(outPath, providers, outcomes);
        Console.WriteLine($"\nReport saved to: {outPath}");
        var passed = outcomes.Count(o => o.HardPass);
        var avgScore = outcomes.Where(o => o.HardPass).Select(o => o.JudgeAvg).DefaultIfEmpty(0).Average();
        Console.WriteLine($"Summary: {passed}/{outcomes.Count} hard-passed | Average AI Judge Score: {avgScore:0.00}/10");
        return passed == outcomes.Count ? 0 : 1;
    }

    private static (bool Pass, string Summary, int? UniquePacked) CheckHardRules(EvalScenario s, HttpStatusCode status, string rawBody)
    {
        if (status != HttpStatusCode.OK)
        {
            var snippet = rawBody.Replace('\r', ' ').Replace('\n', ' ').Trim();
            if (snippet.Length > 160) snippet = snippet[..160] + "…";
            return (false, string.IsNullOrEmpty(snippet) ? $"HTTP {(int)status}" : $"HTTP {(int)status}: {snippet}", null);
        }

        try
        {
            using var doc = JsonDocument.Parse(rawBody);
            var root = doc.RootElement;
            int? uniquePacked = null;

            if (s.Category == "QuickSuggest")
            {
                var outfits = root.GetProperty("outfits");
                if (outfits.GetArrayLength() == 0)
                    return (false, "0 outfits returned", null);
                if (s.ExpectedAnchors is { Length: > 0 })
                {
                    var ids = outfits[0].GetProperty("itemIds").EnumerateArray().Select(x => x.GetString()!).ToHashSet(StringComparer.Ordinal);
                    if (!s.ExpectedAnchors.All(ids.Contains))
                        return (false, "Missing anchor item in QuickSuggest", null);
                }
            }
            else if (s.Category == "WeeklyPlan")
            {
                var days = root.GetProperty("days");
                if (days.GetArrayLength() < 3)
                    return (false, "WeeklyPlan < 3 days", null);
                foreach (var day in days.EnumerateArray())
                {
                    if (day.GetProperty("itemIds").GetArrayLength() < 2)
                        return (false, "WeeklyPlan day has < 2 items", null);
                }
                if (s.Id == "W2")
                {
                    var day3Ids = days[2].GetProperty("itemIds").EnumerateArray().Select(x => x.GetString()!).ToHashSet(StringComparer.Ordinal);
                    if (!day3Ids.Contains("d_w_olive_midi"))
                        return (false, "Missing anchor d_w_olive_midi on W2 day 3", null);
                }
            }
            else if (s.Category is "WeeklySwap" or "TravelSwap")
            {
                if (root.GetProperty("status").GetString() != "ok")
                    return (false, $"Swap status={root.GetProperty("status").GetString()}", null);
                if (!root.TryGetProperty("day", out var dayEl) || dayEl.ValueKind != JsonValueKind.Object ||
                    dayEl.GetProperty("itemIds").GetArrayLength() < 2)
                    return (false, "Swap missing valid day outfit", null);
            }
            else if (s.Category == "TravelPack")
            {
                var dest = root.GetProperty("destination");
                if (dest.GetProperty("vibeSummary").GetString()?.Length > 500)
                    return (false, "vibeSummary > 500 chars", null);
                if (dest.TryGetProperty("dressEtiquette", out var etq) && etq.ValueKind == JsonValueKind.String &&
                    etq.GetString()?.Length > 300)
                    return (false, "dressEtiquette > 300 chars", null);
                if (root.GetProperty("agentSteps").GetArrayLength() > 6)
                    return (false, "agentSteps > 6", null);
                var summary = root.GetProperty("packingSummary");
                uniquePacked = summary.GetProperty("uniqueItemCount").GetInt32();
                if (summary.GetProperty("packingTips").GetArrayLength() > 5)
                    return (false, "packingTips > 5", uniquePacked);
            }

            if (s.ExpectedGender == "men" && rawBody.Contains("_w_", StringComparison.Ordinal))
                return (false, "Women item leaked in men scenario", uniquePacked);
            if (s.ExpectedGender == "women" && rawBody.Contains("_m_", StringComparison.Ordinal))
                return (false, "Men item leaked in women scenario", uniquePacked);

            return (true, "Hard rules OK", uniquePacked);
        }
        catch (Exception ex)
        {
            return (false, $"Parse error: {ex.Message}", null);
        }
    }

    private static async Task<(double Avg, string Note)> JudgeAsync(ILlmChatOrchestrator judge, EvalScenario scenario, string responseJson)
    {
        const string systemPrompt = """
            You are a strict fashion stylist evaluator. Score the ClosetMind API response from 1 to 10 on 5 dimensions based on the request and expectedCriteria:
            1. aestheticHarmony (color, pattern, silhouette)
            2. weatherSeasonFit (temperature, rain, wind, UV, season)
            3. contextOccasionFit (destination culture/terrain/photo, occasion)
            4. capsuleOrRotation (minimal packing efficiency or wear rotation)
            5. explanationQuality (accurate, natural Vietnamese, zero hallucination)
            Return JSON matching schema with a 1-sentence Vietnamese critique.
            """;

        using var parsedResp = JsonDocument.Parse(responseJson);
        var userContent = JsonSerializer.Serialize(new
        {
            scenario.Id,
            scenario.Title,
            scenario.ExpectedCriteria,
            request = scenario.Payload,
            response = parsedResp.RootElement
        });

        var schema = new
        {
            type = "object",
            properties = new
            {
                aestheticHarmony = new { type = "integer" },
                weatherSeasonFit = new { type = "integer" },
                contextOccasionFit = new { type = "integer" },
                capsuleOrRotation = new { type = "integer" },
                explanationQuality = new { type = "integer" },
                critiqueVi = new { type = "string" }
            },
            required = new[] { "aestheticHarmony", "weatherSeasonFit", "contextOccasionFit", "capsuleOrRotation", "explanationQuality", "critiqueVi" },
            additionalProperties = false
        };

        try
        {
            var raw = await judge.CompleteJsonAsync(
                new LlmJsonRequest("eval_judge", systemPrompt, userContent, schema, MaxOutputTokens: 1024, ReasoningEffort: LlmReasoningEffort.Low, TaskRole: LlmTaskRole.Fast),
                CancellationToken.None);
            using var doc = JsonDocument.Parse(raw);
            var r = doc.RootElement;
            var avg = (r.GetProperty("aestheticHarmony").GetDouble() +
                       r.GetProperty("weatherSeasonFit").GetDouble() +
                       r.GetProperty("contextOccasionFit").GetDouble() +
                       r.GetProperty("capsuleOrRotation").GetDouble() +
                       r.GetProperty("explanationQuality").GetDouble()) / 5.0;
            return (Math.Round(avg, 1), r.GetProperty("critiqueVi").GetString() ?? "");
        }
        catch (Exception ex)
        {
            var msg = $"Judge call failed: {ex.GetType().Name} - {ex.Message}".Replace('\r', ' ').Replace('\n', ' ');
            if (msg.Length > 120) msg = msg[..120] + "…";
            return (0.0, msg);
        }
    }

    private static void WriteMarkdownReport(string outPath, string[] providers, List<EvalOutcome> outcomes)
    {
        var sb = new StringBuilder();
        sb.AppendLine("# ClosetMind AI Core Live Evaluation Report");
        sb.AppendLine($"- **Generated UTC:** {DateTimeOffset.UtcNow:yyyy-MM-dd HH:mm:ss}");
        sb.AppendLine($"- **Providers:** {string.Join(", ", providers)}");
        sb.AppendLine();
        sb.AppendLine("| ID | Nhóm | Tình huống | Hard | Điểm TB | Vali (món) | Thời gian | Nhận xét giám khảo AI |");
        sb.AppendLine("|---|---|---|---|---:|---:|---:|---|");
        foreach (var o in outcomes)
        {
            var status = o.HardPass ? "PASS" : $"FAIL ({o.HardSummary})";
            var packed = o.UniquePackedItems?.ToString() ?? "-";
            sb.AppendLine($"| {o.Scenario.Id} | {o.Scenario.Category} | {o.Scenario.Title} | {status} | {o.JudgeAvg:0.0}/10 | {packed} | {o.LatencyMs}ms | {o.JudgeNote.Replace("|", "/")} |");
        }
        Directory.CreateDirectory(Path.GetDirectoryName(outPath)!);
        File.WriteAllText(outPath, sb.ToString(), Encoding.UTF8);
    }

    private static async Task<object> PreparePayloadAsync(HttpClient client, EvalScenario scenario)
    {
        if (scenario.Endpoint != "/api/outfit-suggestions")
            return scenario.Payload;

        var node = JsonSerializer.SerializeToNode(scenario.Payload)?.AsObject();
        if (node is null ||
            !node.TryGetPropertyValue("preferences", out var prefNode) ||
            prefNode is null ||
            string.IsNullOrWhiteSpace(prefNode.GetValue<string>()))
        {
            return scenario.Payload;
        }

        using var prefResp = await client.PostAsJsonAsync("/api/outfit-suggestions/preferences", node);
        if (!prefResp.IsSuccessStatusCode)
            return scenario.Payload;

        var prefBody = await prefResp.Content.ReadFromJsonAsync<JsonElement>();
        if (prefBody.TryGetProperty("confirmationToken", out var tokenEl) && tokenEl.ValueKind == JsonValueKind.String)
            node["confirmationToken"] = tokenEl.GetString();

        return node;
    }

    private static string? ReadArg(string[] args, string flag)
    {
        for (var i = 0; i < args.Length - 1; i++)
        {
            if (string.Equals(args[i], flag, StringComparison.OrdinalIgnoreCase))
                return args[i + 1];
        }
        return null;
    }

    private sealed class LiveEvalFactory : WebApplicationFactory<ClosetMind.Api.Program>
    {
        protected override void ConfigureWebHost(IWebHostBuilder builder)
        {
            builder.UseContentRoot(Path.GetFullPath(Path.Combine(AppContext.BaseDirectory, "../../../../../src/ClosetMind.Api")));
            builder.UseEnvironment("Testing");
            builder.ConfigureAppConfiguration((_, config) =>
            {
                config.AddInMemoryCollection(new Dictionary<string, string?>
                {
                    ["Auth:Enabled"] = "false",
                    ["ConfirmationToken:Secret"] = "eval-confirmation-token-secret-at-least-32-bytes!",
                    ["RateLimit:StandardPerMinute"] = "1000",
                    ["RateLimit:StandardDailyPerUser"] = "10000",
                    ["Logging:LogLevel:Default"] = "Warning"
                });
            });
        }
    }
}
