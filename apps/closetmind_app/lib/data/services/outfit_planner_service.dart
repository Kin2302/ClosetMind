import '../../domain/models/garment_item.dart';
import '../../domain/models/planner_models.dart';
import 'closet_api_client.dart';

/// Dữ liệu chung gửi kèm mọi yêu cầu phối đồ.
class PlannerContext {
  PlannerContext({
    required List<GarmentItem> items,
    required this.stylePreset,
    required this.styleMemory,
    this.location,
  }) : items = _pickItems(items, styleMemory.avoidedItemIds);

  static const int maxItems = 200;

  final List<GarmentItem> items;
  final String stylePreset;
  final StyleMemory styleMemory;
  final CityOption? location;

  Set<String> get itemIds => items.map((e) => e.id).toSet();

  Map<String, dynamic> toJson() => {
    'stylePreset': stylePreset,
    'styleMemory': styleMemory.toRequestJson(itemIds),
    'items': [for (final item in items) item.toBackendOutfitItemJson()],
  };

  /// Backend nhận tối đa 200 món: ưu tiên món không bị hạn chế, cập nhật gần đây.
  static List<GarmentItem> _pickItems(List<GarmentItem> all, List<String> avoided) {
    if (all.length <= maxItems) return all;
    final skip = avoided.toSet();
    final sorted = [...all]..sort((a, b) {
      final byAvoid = (skip.contains(a.id) ? 1 : 0) - (skip.contains(b.id) ? 1 : 0);
      return byAvoid != 0 ? byAvoid : b.updatedAt.compareTo(a.updatedAt);
    });
    return sorted.take(maxItems).toList();
  }
}

class WeeklyDayRequest {
  const WeeklyDayRequest({required this.date, required this.occasion, this.note});

  final DateTime date;
  final String occasion;
  final String? note;

  Map<String, dynamic> toJson() => {
    'date': dateKey(date),
    'occasion': occasion,
    if (note != null && note!.isNotEmpty) 'note': note,
  };
}

abstract class OutfitPlannerService {
  Future<({List<WeeklyDayPlan> days, String? notice})> generateWeek({
    required PlannerContext context,
    required List<WeeklyDayRequest> days,
  });

  /// `day == null` khi Backend không còn bộ mới (`no_new_outfits`).
  Future<({WeeklyDayPlan? day, String? notice})> swapDay({
    required PlannerContext context,
    required WeeklyDayPlan target,
    required List<List<String>> excluded,
    List<String>? previousDayItemIds,
    List<String>? nextDayItemIds,
  });

  Future<PreferenceAnalysis> analyzePreferences({
    required PlannerContext context,
    required String occasion,
    required String preferences,
  });

  Future<({List<OutfitLook> outfits, String? notice})> suggest({
    required PlannerContext context,
    required String occasion,
    required String preferences,
    String? confirmationToken,
    required List<List<String>> excluded,
  });
}

class ApiOutfitPlannerService implements OutfitPlannerService {
  ApiOutfitPlannerService({required ClosetApiClient apiClient}) : _api = apiClient;

  final ClosetApiClient _api;

  // Groq phía Backend chờ tối đa 60 giây nên app chờ lâu hơn một chút.
  static const Duration _aiTimeout = Duration(seconds: 65);

  Map<String, dynamic>? _location(PlannerContext context) {
    final city = context.location;
    if (city == null) return null;
    return {'latitude': city.latitude, 'longitude': city.longitude};
  }

  @override
  Future<({List<WeeklyDayPlan> days, String? notice})> generateWeek({
    required PlannerContext context,
    required List<WeeklyDayRequest> days,
  }) async {
    final response = await _api.postJson(
      '/api/weekly-outfits',
      {
        'days': [for (final day in days) day.toJson()],
        'location': _location(context),
        ...context.toJson(),
      },
      timeout: _aiTimeout,
    );
    final notesByDate = {for (final day in days) dateKey(day.date): day.note};
    final raw = response['days'];
    final result = [
      if (raw is List)
        for (final entry in raw)
          if (entry is Map<String, dynamic>)
            WeeklyDayPlan.fromBackend(
              entry,
              note: notesByDate[(entry['date'] as String?) ?? ''],
            ),
    ];
    return (days: result, notice: response['notice'] as String?);
  }

  @override
  Future<({WeeklyDayPlan? day, String? notice})> swapDay({
    required PlannerContext context,
    required WeeklyDayPlan target,
    required List<List<String>> excluded,
    List<String>? previousDayItemIds,
    List<String>? nextDayItemIds,
  }) async {
    final response = await _api.postJson(
      '/api/weekly-outfits/swap-day',
      {
        'targetDay': WeeklyDayRequest(
          date: target.dateTime ?? DateTime.now(),
          occasion: target.occasion,
          note: target.note,
        ).toJson(),
        'location': _location(context),
        'currentItemIds': target.itemIds,
        'excludedOutfits': excluded,
        'previousDayItemIds': ?previousDayItemIds,
        'nextDayItemIds': ?nextDayItemIds,
        ...context.toJson(),
      },
      timeout: _aiTimeout,
    );
    final rawDay = response['day'];
    final day = rawDay is Map<String, dynamic>
        ? WeeklyDayPlan.fromBackend(rawDay, note: target.note)
        : null;
    return (day: day, notice: response['notice'] as String?);
  }

  Map<String, dynamic> _suggestionBody(
    PlannerContext context,
    String occasion,
    String preferences,
    String? token,
    List<List<String>> excluded,
  ) => {
    'occasion': occasion,
    if (preferences.isNotEmpty) 'preferences': preferences,
    'confirmationToken': ?token,
    'excludedOutfits': excluded,
    ...context.toJson(),
  };

  @override
  Future<PreferenceAnalysis> analyzePreferences({
    required PlannerContext context,
    required String occasion,
    required String preferences,
  }) async {
    final response = await _api.postJson(
      '/api/outfit-suggestions/preferences',
      _suggestionBody(context, occasion, preferences, null, const []),
      timeout: _aiTimeout,
    );
    return PreferenceAnalysis.fromJson(response);
  }

  @override
  Future<({List<OutfitLook> outfits, String? notice})> suggest({
    required PlannerContext context,
    required String occasion,
    required String preferences,
    String? confirmationToken,
    required List<List<String>> excluded,
  }) async {
    final response = await _api.postJson(
      '/api/outfit-suggestions',
      _suggestionBody(context, occasion, preferences, confirmationToken, excluded),
      timeout: _aiTimeout,
    );
    final raw = response['outfits'];
    final outfits = [
      if (raw is List)
        for (final entry in raw)
          if (entry is Map<String, dynamic>) OutfitLook.fromJson(entry),
    ];
    return (outfits: outfits, notice: response['notice'] as String?);
  }
}
