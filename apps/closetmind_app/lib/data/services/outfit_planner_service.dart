import '../../domain/models/garment_item.dart';
import '../../domain/models/planner_models.dart';
import '../../domain/models/travel_packing_models.dart';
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
  const WeeklyDayRequest({
    required this.date,
    required this.occasion,
    this.note,
    this.anchorItemIds = const [],
  });

  final DateTime date;
  final String occasion;
  final String? note;
  final List<String> anchorItemIds;

  Map<String, dynamic> toJson() => {
    'date': dateKey(date),
    'occasion': occasion,
    if (note != null && note!.isNotEmpty) 'note': note,
    if (anchorItemIds.isNotEmpty) 'anchorItemIds': anchorItemIds,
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
    List<String> anchorItemIds = const [],
  });

  Future<({List<OutfitLook> outfits, String? notice})> suggest({
    required PlannerContext context,
    required String occasion,
    required String preferences,
    String? confirmationToken,
    List<String> anchorItemIds = const [],
    required List<List<String>> excluded,
  });

  Future<TravelPackingPlan> generateTravelPack({
    required PlannerContext context,
    required String destination,
    required List<WeeklyDayRequest> days,
    required List<String> concepts,
    String? userNeeds,
    String packingMode = kDefaultPackingMode,
  });

  Future<({WeeklyDayPlan? day, List<AgentStepTrace> agentSteps, String? notice})>
  swapTravelDay({
    required PlannerContext context,
    required TravelPackingPlan plan,
    required int dayIndex,
  });
}

class ApiOutfitPlannerService implements OutfitPlannerService {
  ApiOutfitPlannerService({required ClosetApiClient apiClient}) : _api = apiClient;

  final ClosetApiClient _api;

  // Groq phía Backend chờ tối đa 60 giây nên app chờ lâu hơn một chút.
  static const Duration _aiTimeout = Duration(seconds: 65);
  static const Duration _travelTimeout = Duration(seconds: 75);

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
    List<String> anchorItemIds,
    List<List<String>> excluded,
  ) {
    final loc = _location(context);
    return {
      'occasion': occasion,
      if (preferences.isNotEmpty) 'preferences': preferences,
      'confirmationToken': ?token,
      'location': ?loc,
      if (anchorItemIds.isNotEmpty) 'anchorItemIds': anchorItemIds,
      'excludedOutfits': excluded,
      ...context.toJson(),
    };
  }

  @override
  Future<PreferenceAnalysis> analyzePreferences({
    required PlannerContext context,
    required String occasion,
    required String preferences,
    List<String> anchorItemIds = const [],
  }) async {
    final response = await _api.postJson(
      '/api/outfit-suggestions/preferences',
      _suggestionBody(
        context,
        occasion,
        preferences,
        null,
        anchorItemIds,
        const [],
      ),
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
    List<String> anchorItemIds = const [],
    required List<List<String>> excluded,
  }) async {
    final response = await _api.postJson(
      '/api/outfit-suggestions',
      _suggestionBody(
        context,
        occasion,
        preferences,
        confirmationToken,
        anchorItemIds,
        excluded,
      ),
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

  @override
  Future<TravelPackingPlan> generateTravelPack({
    required PlannerContext context,
    required String destination,
    required List<WeeklyDayRequest> days,
    required List<String> concepts,
    String? userNeeds,
    String packingMode = kDefaultPackingMode,
  }) async {
    final cleanDest = destination.trim();
    final safeDest = cleanDest.length > 120
        ? cleanDest.substring(0, 120)
        : cleanDest;
    final cleanConcepts = concepts
        .map((c) => c.trim())
        .where((c) => c.isNotEmpty)
        .take(kMaxPackingConcepts)
        .toList(growable: false);
    final cleanNeeds = (userNeeds ?? '').trim();
    final safeNeeds = cleanNeeds.length > 240
        ? cleanNeeds.substring(0, 240)
        : cleanNeeds;
    final safePackingMode = normalizePackingMode(packingMode);

    final response = await _api.postJson(
      '/api/stylist-agent/travel-pack',
      {
        'destination': safeDest,
        'days': [for (final day in days) day.toJson()],
        'concepts': cleanConcepts,
        if (safeNeeds.isNotEmpty) 'userNeeds': safeNeeds,
        'packingMode': safePackingMode,
        ...context.toJson(),
      },
      timeout: _travelTimeout,
    );

    final notesByDate = {for (final day in days) dateKey(day.date): day.note};
    return TravelPackingPlan.fromBackendJson(
      response,
      fallbackDestination: safeDest,
      concepts: cleanConcepts,
      userNeeds: safeNeeds.isEmpty ? null : safeNeeds,
      notesByDate: notesByDate,
      packingMode: safePackingMode,
    );
  }

  @override
  Future<({WeeklyDayPlan? day, List<AgentStepTrace> agentSteps, String? notice})>
  swapTravelDay({
    required PlannerContext context,
    required TravelPackingPlan plan,
    required int dayIndex,
  }) async {
    final target = plan.days[dayIndex];
    final validIds = context.itemIds;
    final currentItemIds = target.itemIds
        .where(validIds.contains)
        .toList(growable: false);
    final preferredPackedItemIds = plan.packedItemIds
        .where(validIds.contains)
        .take(30)
        .toList(growable: false);
    final excludedOutfits = target.skippedOutfits
        .map((ids) => ids.where(validIds.contains).toList(growable: false))
        .where((ids) => ids.length >= 2)
        .take(WeeklyDayPlan.maxSkipped)
        .toList(growable: false);

    List<String>? neighborIds(int idx) {
      if (idx < 0 || idx >= plan.days.length) return null;
      final ids = plan.days[idx].itemIds
          .where(validIds.contains)
          .toList(growable: false);
      return ids.isEmpty ? null : ids;
    }

    final previousDayItemIds = neighborIds(dayIndex - 1);
    final nextDayItemIds = neighborIds(dayIndex + 1);
    final lat = plan.latitude;
    final lng = plan.longitude;
    final summary = plan.vibeSummary.trim();
    final safeSummary = summary.length > 400
        ? summary.substring(0, 400)
        : summary;

    final response = await _api.postJson(
      '/api/stylist-agent/travel-pack/swap-day',
      {
        'destination': plan.destination,
        if (lat != null && lng != null)
          'location': {'latitude': lat, 'longitude': lng},
        'targetDay': WeeklyDayRequest(
          date: target.dateTime ?? DateTime.now(),
          occasion: target.occasion,
          note: target.note,
        ).toJson(),
        'concepts': plan.concepts,
        if (plan.userNeeds != null && plan.userNeeds!.trim().isNotEmpty)
          'userNeeds': plan.userNeeds!.trim(),
        if (safeSummary.isNotEmpty) 'destinationSummary': safeSummary,
        'packingMode': normalizePackingMode(plan.packingMode),
        ...context.toJson(),
        'currentItemIds': currentItemIds.length >= 2
            ? currentItemIds
            : target.itemIds,
        'preferredPackedItemIds': preferredPackedItemIds,
        'excludedOutfits': excludedOutfits,
        'previousDayItemIds': ?previousDayItemIds,
        'nextDayItemIds': ?nextDayItemIds,
      },
      timeout: _travelTimeout,
    );

    final rawDay = response['day'];
    final day = rawDay is Map
        ? WeeklyDayPlan.fromBackend(
            Map<String, dynamic>.from(rawDay),
            note: target.note,
          )
        : null;

    final rawSteps = response['agentSteps'];
    final steps = <AgentStepTrace>[];
    if (rawSteps is List) {
      for (final entry in rawSteps) {
        final parsed = AgentStepTrace.tryParse(entry);
        if (parsed != null) {
          steps.add(parsed);
          if (steps.length >= kMaxAgentSteps) break;
        }
      }
    }

    final rawNotice = response['notice'];
    final notice = rawNotice is String && rawNotice.trim().isNotEmpty
        ? rawNotice.trim()
        : null;

    return (day: day, agentSteps: steps, notice: notice);
  }
}
