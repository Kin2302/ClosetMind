namespace ClosetMind.Application.Models;

public sealed record OutfitRule(string Mode, string Category, string Field, string Value);

public sealed record OutfitPreferenceAnalysis(
    string Status,
    string[] Conditions,
    string SoftPreferences,
    string[] Issues,
    string? ConfirmationToken = null);

// Nội dung được backend bảo vệ; mobile chỉ giữ mã, không thực thi quy tắc.
public sealed record ConfirmedOutfitPreferences(
    string Occasion,
    string Preferences,
    OutfitRule[] Rules,
    string SoftPreferences);
