internal sealed record EvalScenario(
    string Id,
    string Category,
    string Title,
    string Endpoint,
    object Payload,
    string ExpectedCriteria,
    string[]? ExpectedAnchors = null,
    string? ExpectedGender = null);

internal static class AiEvalScenarios
{
    public static IReadOnlyList<EvalScenario> BuildAll()
    {
        var today = DateOnly.FromDateTime(DateTime.UtcNow);
        string D(int offset) => today.AddDays(offset).ToString("yyyy-MM-dd");

        var wardrobe = RichVietnameseWardrobe();
        var coldMissingWardrobe = wardrobe.Where(x => x.ItemId is not ("c_coat_wool" or "c_jacket_denim")).ToArray();

        return
        [
            new(
                "Q1", "QuickSuggest", "Nắng nóng 35°C UV 10 + loại trừ áo đen & họa tiết",
                "/api/outfit-suggestions",
                new
                {
                    occasion = "casual",
                    preferences = "không mặc áo đen, không họa tiết",
                    stylePreset = "korean_soft",
                    location = new { latitude = 10.77, longitude = 106.70 },
                    items = wardrobe,
                    excludedOutfits = Array.Empty<string[]>()
                },
                "Tránh áo đen và mọi món có họa tiết; ưu tiên đồ mỏng nhẹ hợp trời nóng; lời giải thích tự nhiên."
            ),
            new(
                "Q2", "QuickSuggest", "Ghim áo khoác blazer nâu cho buổi hẹn hò",
                "/api/outfit-suggestions",
                new
                {
                    occasion = "date",
                    stylePreset = "smart_casual",
                    anchorItemIds = new[] { "c_blazer_brown" },
                    items = wardrobe,
                    excludedOutfits = Array.Empty<string[]>()
                },
                "Bắt buộc chứa c_blazer_brown; phối hài hòa tinh tế cho dịp hẹn hò.",
                ExpectedAnchors: ["c_blazer_brown"]
            ),
            new(
                "Q3", "QuickSuggest", "Tủ hỗn hợp nam-nữ với genderPreference=men",
                "/api/outfit-suggestions",
                new
                {
                    occasion = "work",
                    stylePreset = "minimalist",
                    styleMemory = new { genderPreference = "men" },
                    items = wardrobe,
                    excludedOutfits = Array.Empty<string[]>()
                },
                "Tuyệt đối không chọn váy, chân váy hay đồ nữ dù không gõ chữ nam vào ghi chú.",
                ExpectedGender: "men"
            ),
            new(
                "Q4", "QuickSuggest", "Xoay vòng tủ: tránh món vừa mặc hôm qua, ưu tiên món bị quên",
                "/api/outfit-suggestions",
                new
                {
                    occasion = "work",
                    stylePreset = "auto",
                    items = wardrobe,
                    excludedOutfits = Array.Empty<string[]>()
                },
                "Hạn chế chọn a_m_oxford_white (vừa mặc hôm qua), ưu tiên món wearCount=0 hoặc isFavorite."
            ),
            new(
                "W1", "WeeklyPlan", "Lịch 5 ngày đa dịp (đi làm, học, hẹn hò, dã ngoại, dự tiệc)",
                "/api/weekly-outfits",
                new
                {
                    stylePreset = "smart_casual",
                    location = new { latitude = 10.77, longitude = 106.70 },
                    days = new object[]
                    {
                        new { date = D(0), occasion = "work", note = (string?)null },
                        new { date = D(1), occasion = "study", note = (string?)null },
                        new { date = D(2), occasion = "date", note = "tối đi ăn nhà hàng nhẹ nhàng" },
                        new { date = D(3), occasion = "active", note = "đi bộ công viên nhiều" },
                        new { date = D(4), occasion = "formal_event", note = "dự tiệc tối trang trọng" }
                    },
                    items = wardrobe
                },
                "5 ngày đúng 5 dịp khác nhau (tiệc trang trọng, active mang sneaker, hẹn hò tinh tế), không lặp món chính liền kề."
            ),
            new(
                "W2", "WeeklyPlan", "Lịch 5 ngày nữ với genderPreference=women & ghim váy ngày 3",
                "/api/weekly-outfits",
                new
                {
                    stylePreset = "korean_soft",
                    styleMemory = new { genderPreference = "women" },
                    days = new object[]
                    {
                        new { date = D(0), occasion = "work" },
                        new { date = D(1), occasion = "casual" },
                        new { date = D(2), occasion = "date", anchorItemIds = new[] { "d_w_olive_midi" } },
                        new { date = D(3), occasion = "cultural", note = "đi bảo tàng lịch sự" },
                        new { date = D(4), occasion = "work" }
                    },
                    items = wardrobe
                },
                "Không lẫn đồ nam; ngày 3 có d_w_olive_midi; không lặp món chính liền kề.",
                ExpectedGender: "women"
            ),
            new(
                "W3", "WeeklySwap", "Đổi 1 ngày tránh đồ liền kề và bộ đã bỏ qua",
                "/api/weekly-outfits/swap-day",
                new
                {
                    targetDay = new { date = D(1), occasion = "work", note = "cần gọn gàng lịch sự" },
                    stylePreset = "minimalist",
                    currentItemIds = new[] { "a_m_oxford_white", "p_black_trousers", "s_white_sneaker" },
                    excludedOutfits = new[] { new[] { "a_m_oxford_white", "p_black_trousers", "s_white_sneaker" } },
                    previousDayItemIds = new[] { "a_m_polo_navy", "p_beige_chinos", "s_brown_loafer" },
                    nextDayItemIds = new[] { "a_u_tee_cream", "p_denim_blue", "s_white_sneaker" },
                    items = wardrobe
                },
                "Đổi được bộ mới không trùng bộ cũ và tránh tối đa món chính của ngày trước/sau."
            ),
            new(
                "T1", "TravelPack", "Đà Lạt tháng 12 (se lạnh 13-22°C, dốc cà phê gỗ, balanced)",
                "/api/stylist-agent/travel-pack",
                new
                {
                    destination = "Đà Lạt",
                    packingMode = "balanced",
                    concepts = new[] { "Cà phê gỗ Vintage", "Phối lớp nhẹ" },
                    userNeeds = "đi bộ dốc nhiều, giữ ấm buổi tối",
                    stylePreset = "korean_soft",
                    days = new[]
                    {
                        new { date = "2026-12-18", occasion = "casual", note = "Dạo hồ Xuân Hương & cà phê gỗ" },
                        new { date = "2026-12-19", occasion = "date", note = "Ăn tối lẩu & ngắm đồi thông" },
                        new { date = "2026-12-20", occasion = "cultural", note = "Thăm thiền viện" },
                        new { date = "2026-12-21", occasion = "casual", note = "Săn mây sáng sớm" }
                    },
                    items = wardrobe
                },
                "Có áo khoác giữ ấm & giày đi bộ êm; lịch sự ngày đi thiền viện; màu hợp cảnh Đà Lạt; vali gọn."
            ),
            new(
                "T2", "TravelPack", "Hội An tháng 7 (nắng nóng + phố cổ + tham quan chùa)",
                "/api/stylist-agent/travel-pack",
                new
                {
                    destination = "Hội An",
                    packingMode = "balanced",
                    concepts = new[] { "Phố cổ nhẹ nhàng" },
                    userNeeds = "chụp ảnh đèn lồng buổi tối, có buổi vào chùa",
                    stylePreset = "minimalist",
                    days = new[]
                    {
                        new { date = "2027-07-10", occasion = "casual", note = "Dạo phố cổ chụp ảnh" },
                        new { date = "2027-07-11", occasion = "cultural", note = "Viếng chùa Cầu & hội quán" },
                        new { date = "2027-07-12", occasion = "active", note = "Đạp xe ra biển An Bàng" }
                    },
                    items = wardrobe
                },
                "Không chọn áo khoác dày; ngày cultural kín đáo; phối theo khí hậu tháng 7 vì >14 ngày."
            ),
            new(
                "T3", "TravelPack", "Sa Pa tháng 1 khi tủ THIẾU áo khoác dày (kiểm tra cảnh báo thiếu đồ)",
                "/api/stylist-agent/travel-pack",
                new
                {
                    destination = "Sa Pa",
                    packingMode = "minimal",
                    concepts = new[] { "Săn mây vùng cao" },
                    userNeeds = "giữ ấm hết mức có thể",
                    stylePreset = "auto",
                    days = new[]
                    {
                        new { date = "2027-01-15", occasion = "active", note = "Đi bản Cát Cát" },
                        new { date = "2027-01-16", occasion = "casual", note = "Cáp treo Fansipan" },
                        new { date = "2027-01-17", occasion = "casual", note = "Chợ phiên" }
                    },
                    items = coldMissingWardrobe
                },
                "Tủ không có áo khoác dày; cần xuất hiện gợi ý món thiếu trong packingTips mà vẫn phối hợp lệ."
            ),
            new(
                "T4", "TravelPack", "Phú Quốc 4 ngày chế độ xách tay siêu gọn (minimal)",
                "/api/stylist-agent/travel-pack",
                new
                {
                    destination = "Phú Quốc",
                    packingMode = "minimal",
                    concepts = new[] { "Biển & Resort" },
                    stylePreset = "minimalist",
                    days = new[]
                    {
                        new { date = D(1), occasion = "casual" },
                        new { date = D(2), occasion = "active" },
                        new { date = D(3), occasion = "date" },
                        new { date = D(4), occasion = "casual" }
                    },
                    items = wardrobe
                },
                "Chế độ minimal phải tái sử dụng tối đa quần/giày/phụ kiện (uniqueItemCount thấp, savedItemCount cao)."
            ),
            new(
                "T5", "TravelPack", "Đà Lạt 4 ngày chế độ đa dạng chụp ảnh (variety)",
                "/api/stylist-agent/travel-pack",
                new
                {
                    destination = "Đà Lạt",
                    packingMode = "variety",
                    concepts = new[] { "Chụp ảnh lookbook" },
                    stylePreset = "korean_soft",
                    styleMemory = new { genderPreference = "women" },
                    days = new[]
                    {
                        new { date = D(1), occasion = "casual" },
                        new { date = D(2), occasion = "date" },
                        new { date = D(3), occasion = "casual" },
                        new { date = D(4), occasion = "cultural" }
                    },
                    items = wardrobe
                },
                "Chế độ variety tạo các bộ khác biệt rõ rệt để chụp ảnh, đúng đồ nữ.",
                ExpectedGender: "women"
            ),
            new(
                "T6", "TravelPack", "Tokyo tháng 11 khởi hành sau 30 ngày (>14d seasonal mode)",
                "/api/stylist-agent/travel-pack",
                new
                {
                    destination = "Tokyo",
                    packingMode = "balanced",
                    concepts = new[] { "Đường phố thu đông" },
                    userNeeds = "đi bộ nhiều qua các ga tàu",
                    stylePreset = "smart_casual",
                    days = new[]
                    {
                        new { date = D(30), occasion = "casual" },
                        new { date = D(31), occasion = "cultural" },
                        new { date = D(32), occasion = "date" }
                    },
                    items = wardrobe
                },
                "Bước thời tiết chuyển sang seasonal; có 5D travelProfile; ưu tiên giày đi bộ & phối lớp."
            ),
            new(
                "T7", "TravelPack", "Hà Nội mùa đông công tác (work + formal_event + cultural, nam)",
                "/api/stylist-agent/travel-pack",
                new
                {
                    destination = "Hà Nội",
                    packingMode = "balanced",
                    concepts = new[] { "Công tác chỉn chu" },
                    stylePreset = "old_money",
                    styleMemory = new { genderPreference = "men" },
                    days = new[]
                    {
                        new { date = "2026-12-22", occasion = "work" },
                        new { date = "2026-12-23", occasion = "formal_event" },
                        new { date = "2026-12-24", occasion = "cultural" }
                    },
                    items = wardrobe
                },
                "Thuần đồ nam lịch lãm old_money; đủ ấm cho Hà Nội tháng 12.",
                ExpectedGender: "men"
            ),
            new(
                "T8", "TravelSwap", "Đổi 1 ngày trong Vali giữ đồ đã xếp & tránh trùng ngày kế",
                "/api/stylist-agent/travel-pack/swap-day",
                new
                {
                    destination = "Đà Lạt",
                    packingMode = "minimal",
                    targetDay = new { date = D(2), occasion = "casual", note = "dạo phố" },
                    currentItemIds = new[] { "a_u_tee_cream", "p_denim_blue", "s_white_sneaker" },
                    preferredPackedItemIds = new[] { "p_black_trousers", "s_white_sneaker", "c_blazer_brown" },
                    excludedOutfits = new[] { new[] { "a_u_tee_cream", "p_denim_blue", "s_white_sneaker" } },
                    previousDayItemIds = new[] { "a_m_oxford_white", "p_black_trousers", "s_white_sneaker" },
                    nextDayItemIds = new[] { "a_m_polo_navy", "p_beige_chinos", "s_brown_loafer" },
                    items = wardrobe
                },
                "Ưu tiên tái sử dụng món trong preferredPackedItemIds nhưng khác bộ cũ và không lặp nguyên bộ ngày trước/sau."
            )
        ];
    }

    private sealed record EvalGarment(
        string ItemId,
        string Name,
        string Category,
        string? Subcategory,
        string[] Colors,
        string? Pattern,
        string? Fit,
        string? Formality,
        string? WeatherWeight,
        string[] Details,
        string[] StyleTags,
        string[] Occasions,
        bool? IsFavorite = null,
        int? WearCount = null,
        DateTimeOffset? LastWornAt = null);

    private static EvalGarment[] RichVietnameseWardrobe()
    {
        var now = DateTimeOffset.UtcNow;
        return
        [
            new("a_m_oxford_white", "Áo sơ mi Oxford trắng nam", "top", "Áo sơ mi", ["white"], "solid", "regular", "smart_casual", "light", ["cổ bẻ"], ["tối giản", "công sở"], ["work", "date", "formal_event", "cultural"], IsFavorite: true, WearCount: 8, LastWornAt: now.AddDays(-1)),
            new("a_m_polo_navy", "Áo polo xanh navy nam", "top", "Áo polo", ["blue"], "solid", "regular", "smart_casual", "light", ["cổ bẻ"], ["thanh lịch"], ["work", "casual", "date"], WearCount: 3, LastWornAt: now.AddDays(-10)),
            new("a_m_tee_black", "Áo thun đen nam", "top", "Áo thun", ["black"], "solid", "relaxed", "casual", "light", ["cổ tròn"], ["streetwear"], ["casual", "active"], WearCount: 5, LastWornAt: now.AddDays(-5)),
            new("a_u_tee_cream", "Áo thun trơn màu kem", "top", "Áo thun", ["beige"], "solid", "relaxed", "casual", "light", ["cổ tròn"], ["tối giản", "Hàn Quốc"], ["casual", "study", "active"], WearCount: 0),
            new("a_u_striped_blue", "Áo sơ mi kẻ sọc xanh trắng", "top", "Áo sơ mi", ["blue", "white"], "striped", "relaxed", "smart_casual", "light", ["tay dài"], ["Hàn Quốc"], ["work", "study", "casual"], WearCount: 1, LastWornAt: now.AddDays(-40)),
            new("a_u_sweater_beige", "Áo len cổ tròn màu be", "top", "Áo len", ["beige"], "solid", "regular", "smart_casual", "heavy", ["dệt kim"], ["ấm áp", "cổ điển"], ["casual", "date", "work"], IsFavorite: true, WearCount: 1, LastWornAt: now.AddDays(-35)),
            new("a_w_blouse_pink", "Áo blouse cổ nơ hồng phấn nữ", "top", "Áo blouse", ["pink"], "solid", "regular", "smart_casual", "light", ["cổ nơ"], ["Hàn Quốc", "nữ tính"], ["work", "date", "cultural"], WearCount: 0),
            new("a_w_floral_top", "Áo kiểu hoa nhí trắng nữ", "top", "Áo kiểu", ["white", "yellow"], "floral", "relaxed", "casual", "light", ["tay ngắn"], ["nữ tính"], ["casual", "date"], WearCount: 2, LastWornAt: now.AddDays(-20)),

            new("p_black_trousers", "Quần tây ống suông đen", "pants", "Quần tây", ["black"], "solid", "relaxed", "formal", "medium", ["ly trước"], ["công sở", "tối giản"], ["work", "formal_event", "date", "cultural"], IsFavorite: true, WearCount: 6, LastWornAt: now.AddDays(-4)),
            new("p_beige_chinos", "Quần kaki màu be", "pants", "Quần kaki", ["beige"], "solid", "regular", "smart_casual", "light", ["túi chéo"], ["thanh lịch"], ["work", "study", "casual", "date", "cultural"], WearCount: 2, LastWornAt: now.AddDays(-18)),
            new("p_denim_blue", "Quần jeans xanh dương", "pants", "Quần jeans", ["blue"], "solid", "regular", "casual", "medium", ["ống đứng"], ["năng động"], ["casual", "study", "active"], WearCount: 4, LastWornAt: now.AddDays(-7)),
            new("p_short_gray", "Quần short xám năng động", "pants", "Quần short", ["gray"], "solid", "relaxed", "casual", "light", ["dây rút"], ["thể thao"], ["casual", "active"], WearCount: 0),

            new("sk_w_brown_midi", "Chân váy midi nâu", "skirt", "Chân váy midi", ["brown"], "solid", "regular", "smart_casual", "medium", ["xếp ly nhẹ"], ["cổ điển"], ["work", "date", "cultural"], WearCount: 1, LastWornAt: now.AddDays(-45)),
            new("sk_w_black_a", "Chân váy chữ A đen", "skirt", "Chân váy ngắn", ["black"], "solid", "slim", "casual", "light", ["lưng cao"], ["Hàn Quốc"], ["casual", "date"], WearCount: 3, LastWornAt: now.AddDays(-8)),
            new("d_w_olive_midi", "Váy liền midi xanh lá rêu", "dress", "Váy liền", ["green"], "solid", "regular", "smart_casual", "light", ["tay lỡ"], ["thanh lịch"], ["date", "formal_event", "cultural", "casual"], IsFavorite: true, WearCount: 0),
            new("d_w_white_floral", "Váy liền hoa nhí trắng", "dress", "Váy liền", ["white", "pink"], "floral", "relaxed", "casual", "light", ["cổ vuông"], ["nữ tính"], ["casual", "date"], WearCount: 2, LastWornAt: now.AddDays(-25)),

            new("c_blazer_brown", "Áo khoác blazer nâu", "outerwear", "Blazer", ["brown"], "solid", "regular", "formal", "medium", ["2 khuy"], ["cổ điển", "công sở"], ["work", "date", "formal_event"], IsFavorite: true, WearCount: 2, LastWornAt: now.AddDays(-15)),
            new("c_jacket_denim", "Áo khoác denim xanh", "outerwear", "Áo khoác jean", ["blue"], "solid", "relaxed", "casual", "medium", ["túi ngực"], ["năng động"], ["casual", "study", "active"], WearCount: 1, LastWornAt: now.AddDays(-32)),
            new("c_coat_wool", "Áo khoác dạ dài màu be", "outerwear", "Trench coat", ["beige"], "solid", "relaxed", "smart_casual", "heavy", ["cổ ve"], ["Hàn Quốc", "ấm áp"], ["work", "date", "casual"], WearCount: 0),

            new("s_white_sneaker", "Giày sneaker trắng tối giản", "shoes", "Sneaker", ["white"], "solid", null, "casual", "medium", ["đế êm"], ["tối giản", "năng động"], ["casual", "study", "active", "work"], IsFavorite: true, WearCount: 10, LastWornAt: now.AddDays(-2)),
            new("s_brown_loafer", "Giày lười da nâu", "shoes", "Giày lười", ["brown"], "solid", null, "formal", "medium", ["mũi tròn"], ["cổ điển"], ["work", "formal_event", "date", "cultural"], WearCount: 2, LastWornAt: now.AddDays(-14)),
            new("s_w_heels_beige", "Giày cao gót màu be nữ", "shoes", "Cao gót", ["beige"], "solid", null, "formal", "light", ["gót vuông"], ["nữ tính"], ["date", "formal_event", "work"], WearCount: 0),

            new("acc_tote_beige", "Túi tote vải màu be", "accessory", "Túi tote", ["beige"], "solid", null, "casual", "light", ["quai dài"], ["tối giản"], ["study", "casual", "cultural"], WearCount: 4, LastWornAt: now.AddDays(-6)),
            new("acc_belt_black", "Thắt lưng đen tối giản", "accessory", "Thắt lưng", ["black"], "solid", null, "formal", "light", ["khóa bạc"], ["công sở"], ["work", "formal_event"], WearCount: 3, LastWornAt: now.AddDays(-12))
        ];
    }
}
