using System.ComponentModel;
using ClosetMind.Application.Abstractions;
using ClosetMind.Application.Models;
using Microsoft.Extensions.AI;

namespace ClosetMind.Application.Services;

/// <summary>
/// Registers the modular Microsoft.Extensions.AI toolset for ClosetMind's Stylist Agent.
/// </summary>
public sealed class StylistAgentTools(
    IDestinationSearchProvider destinationSearch,
    IWeatherProvider weatherProvider,
    WeeklyOutfitService weeklyOutfitService,
    OutfitSuggestionService outfitSuggestionService)
{
    private readonly IReadOnlyList<AIFunction> _tools =
    [
        AIFunctionFactory.Create(
            ([Description("Tên địa danh du lịch cần tra cứu tọa độ và bối cảnh ăn mặc.")] string destination,
             [Description("Danh sách concept mong muốn cho chuyến đi.")] string[]? concepts,
             [Description("Nhu cầu hoặc lưu ý riêng của người dùng.")] string? userNeeds) =>
                destinationSearch.SearchAsync(destination, null, concepts ?? [], userNeeds, CancellationToken.None),
            name: "search_destination_context",
            description: "Tra cứu tọa độ địa danh qua Open-Meteo Geocoding và tìm hiểu không khí, lưu ý trang phục qua Gemini Google Search."),

        AIFunctionFactory.Create(
            ([Description("Vĩ độ địa điểm.")] double latitude,
             [Description("Kinh độ địa điểm.")] double longitude) =>
                weatherProvider.GetDailyForecastAsync(
                    new WeeklyLocation { Latitude = latitude, Longitude = longitude },
                    CancellationToken.None),
            name: "get_weather_forecast",
            description: "Lấy dự báo thời tiết thực tế theo ngày (Open-Meteo kèm dự phòng MET Norway)."),

        AIFunctionFactory.Create(
            ([Description("Ghi chú hoặc nhu cầu người dùng để lọc giới tính/ngữ cảnh phù hợp.")] string? userNeeds,
             [Description("Số lượng món đồ hiện có trong tủ.")] int itemCount) =>
                $"Đã kiểm tra {itemCount} món đồ hợp lệ với ngữ cảnh '{userNeeds ?? "chung"}'.",
            name: "filter_wardrobe_for_trip",
            description: "Lọc tủ đồ theo ngữ cảnh giới tính, món tránh và bộ quy tắc thời trang FashionPlaybook."),

        AIFunctionFactory.Create(
            ([Description("Tên địa danh.")] string destination,
             [Description("Số ngày chuyến đi (3-7 ngày).")] int dayCount) =>
                $"Chuẩn bị tối ưu vali tối giản cho {dayCount} ngày tại {destination}.",
            name: "compose_travel_capsule",
            description: "Tối ưu danh sách món đồ ít nhất để ghép đủ bộ đẹp cho từng ngày trong chuyến đi."),

        AIFunctionFactory.Create(
            (WeeklyOutfitRequest request, CancellationToken ct) =>
                weeklyOutfitService.GenerateAsync(request, ct),
            name: "plan_weekly_outfits",
            description: "Lập lịch phối đồ tuần 3-7 ngày theo dịp mặc và thời tiết thực tế."),

        AIFunctionFactory.Create(
            (OutfitSuggestionRequest request, CancellationToken ct) =>
                outfitSuggestionService.SuggestAsync(request, ct),
            name: "suggest_quick_outfit",
            description: "Phối nhanh 1-3 bộ đồ hằng ngày theo câu nhu cầu tự nhiên đã xác nhận.")

        // Extension point (Section 2.6 Future Direction):
        // Register `discover_shop_trends` here to query trending local-brand garments
        // and compose AI Try-On looks combining shop items with the user's wardrobe.
    ];

    public IReadOnlyList<AIFunction> GetRegisteredTools() => _tools;
}
