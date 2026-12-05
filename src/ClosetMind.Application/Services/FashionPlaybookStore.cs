using System.Text.Json;

namespace ClosetMind.Application.Services;

public sealed record FashionCoreRules(string Color, string Proportion, string Pattern, string FormalityAndWeather);

public sealed record FashionStylePreset(string LabelVi, string Summary);

public sealed record PlaybookPromptGuidance(
    FashionCoreRules CoreRules,
    string StylePreset,
    string LabelVi,
    string Summary);

public sealed class FashionPlaybookStore
{
    public static readonly string[] PresetKeys =
    [
        "auto", "minimalist", "smart_casual", "korean_soft", "streetwear", "old_money"
    ];

    private static readonly JsonSerializerOptions Json = new(JsonSerializerDefaults.Web);

    private sealed record PlaybookDocument(
        string Version,
        FashionCoreRules CoreRules,
        Dictionary<string, FashionStylePreset> StylePresets);

    private readonly FashionCoreRules _coreRules;
    private readonly IReadOnlyDictionary<string, FashionStylePreset> _presets;

    public FashionPlaybookStore(params string[] candidatePaths)
    {
        var path = candidatePaths.FirstOrDefault(File.Exists);
        if (string.IsNullOrEmpty(path))
            throw new InvalidOperationException($"Missing required FashionPlaybook.json at: {string.Join(", ", candidatePaths)}.");

        var doc = JsonSerializer.Deserialize<PlaybookDocument>(File.ReadAllText(path), Json)
            ?? throw new InvalidOperationException("FashionPlaybook.json could not be deserialized.");

        if (doc.CoreRules is null ||
            string.IsNullOrWhiteSpace(doc.CoreRules.Color) ||
            string.IsNullOrWhiteSpace(doc.CoreRules.Proportion) ||
            string.IsNullOrWhiteSpace(doc.CoreRules.Pattern) ||
            string.IsNullOrWhiteSpace(doc.CoreRules.FormalityAndWeather))
            throw new InvalidOperationException("FashionPlaybook.json is missing required coreRules fields.");

        if (doc.StylePresets is null)
            throw new InvalidOperationException("FashionPlaybook.json is missing stylePresets.");

        var presets = new Dictionary<string, FashionStylePreset>(StringComparer.Ordinal);
        foreach (var key in PresetKeys)
        {
            if (!doc.StylePresets.TryGetValue(key, out var preset) ||
                preset is null ||
                string.IsNullOrWhiteSpace(preset.LabelVi) ||
                string.IsNullOrWhiteSpace(preset.Summary))
                throw new InvalidOperationException($"FashionPlaybook.json is missing valid stylePreset '{key}'.");
            presets[key] = preset;
        }

        _coreRules = doc.CoreRules;
        _presets = presets;
    }

    public PlaybookPromptGuidance BuildPromptGuidance(string? stylePreset)
    {
        var key = string.IsNullOrWhiteSpace(stylePreset) ? "auto" : stylePreset;
        if (!_presets.TryGetValue(key, out var preset))
        {
            key = "auto";
            preset = _presets[key];
        }
        return new(_coreRules, key, preset.LabelVi, preset.Summary);
    }
}
