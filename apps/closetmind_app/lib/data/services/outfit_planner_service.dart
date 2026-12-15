import '../../domain/models/fashion_ai_models.dart';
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

  Set<String> get embeddableItemIds => items
      .where((e) => isEmbeddableCategory(e.category))
      .map((e) => e.id)
      .toSet();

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
  Future<
    ({
      List<WeeklyDayPlan> days,
      String status,
      String? notice,
      List<String> understood,
      List<MissingItemAlert> missingItems,
    })
  >
  generateWeek({
    required PlannerContext context,
    required List<WeeklyDayRequest> days,
  });

  /// `day == null` khi Backend không còn bộ mới (`exhausted`).
  Future<
    ({
      WeeklyDayPlan? day,
      String status,
      String? notice,
      List<String> understood,
      List<MissingItemAlert> missingItems,
    })
  >
  swapDay({
    required PlannerContext context,
    required WeeklyDayPlan target,
    required List<List<String>> excluded,
    List<String>? previousDayItemIds,
    List<String>? nextDayItemIds,
  });

  Future<
    ({
      List<OutfitLook> outfits,
      String status,
      String? notice,
      List<String> understood,
      List<MissingItemAlert> missingItems,
    })
  >
  suggest({
    required PlannerContext context,
    required String occasion,
    required String preferences,
    List<String> anchorItemIds = const [],
    required List<List<String>> excluded,
  });

  Future<
    ({
      TravelPackingPlan plan,
      String status,
      List<String> understood,
      List<MissingItemAlert> missingItems,
    })
  >
  generateTravelPack({
    required PlannerContext context,
    required String destination,
    required List<WeeklyDayRequest> days,
    required List<String> concepts,
    String? userNeeds,
    String packingMode = kDefaultPackingMode,
  });

  Future<
    ({
      WeeklyDayPlan? day,
      List<AgentStepTrace> agentSteps,
      String status,
      String? notice,
      List<String> understood,
      List<MissingItemAlert> missingItems,
    })
  >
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

  List<WeeklyDayRequest> _filterDayAnchors(
    List<WeeklyDayRequest> days,
    Set<String> embeddableIds,
  ) {
    return [
      for (final day in days)
        WeeklyDayRequest(
          date: day.date,
          occasion: day.occasion,
          note: day.note,
          anchorItemIds: day.anchorItemIds
              .where(embeddableIds.contains)
              .toSet()
              .take(2)
              .toList(growable: false),
        ),
    ];
  }

  List<List<String>> _filterExcluded(
    List<List<String>> raw,
    Set<String> embeddableIds, {
    int maxEntries = 30,
  }) {
    final out = <List<String>>[];
    for (final entry in raw) {
      final clean = entry
          .where(embeddableIds.contains)
          .toSet()
          .toList(growable: false);
      if (clean.isEmpty || clean.length > 6) continue;
      if (out.any((existing) => sameIdSet(existing, clean))) continue;
      out.add(clean);
    }
    return out.length <= maxEntries
        ? out
        : out.sublist(out.length - maxEntries);
  }

  @override
  Future<
    ({
      List<WeeklyDayPlan> days,
      String status,
      String? notice,
      List<String> understood,
      List<MissingItemAlert> missingItems,
    })
  >
  generateWeek({
    required PlannerContext context,
    required List<WeeklyDayRequest> days,
  }) async {
    final safeDays = _filterDayAnchors(days, context.embeddableItemIds);
    final response = await _api.postJson(
      '/api/weekly-outfits',
      {
        'days': [for (final day in safeDays) day.toJson()],
        'location': _location(context),
        ...context.toJson(),
      },
      timeout: _aiTimeout,
    );
    final notesByDate = {for (final day in safeDays) dateKey(day.date): day.note};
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
    return (
      days: result,
      status: (response['status'] as String?) ?? 'ok',
      notice: response['notice'] as String?,
      understood: parseUnderstood(response['understood']),
      missingItems: parseMissingItems(response['missingItems']),
    );
  }

  @override
  Future<
    ({
      WeeklyDayPlan? day,
      String status,
      String? notice,
      List<String> understood,
      List<MissingItemAlert> missingItems,
    })
  >
  swapDay({
    required PlannerContext context,
    required WeeklyDayPlan target,
    required List<List<String>> excluded,
    List<String>? previousDayItemIds,
    List<String>? nextDayItemIds,
  }) async {
    final safeExcluded = _filterExcluded(
      excluded,
      context.embeddableItemIds,
      maxEntries: WeeklyDayPlan.maxSkipped,
    );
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
        'excludedOutfits': safeExcluded,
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
    return (
      day: day,
      status: (response['status'] as String?) ?? 'ok',
      notice: response['notice'] as String?,
      understood: parseUnderstood(response['understood']),
      missingItems: parseMissingItems(response['missingItems']),
    );
  }

  Map<String, dynamic> _suggestionBody(
    PlannerContext context,
    String occasion,
    String preferences,
    List<String> anchorItemIds,
    List<List<String>> excluded,
  ) {
    final loc = _location(context);
    final embeddableIds = context.embeddableItemIds;
    final safeAnchors = anchorItemIds
        .where(embeddableIds.contains)
        .toSet()
        .take(2)
        .toList(growable: false);
    final safeExcluded = _filterExcluded(excluded, embeddableIds);

    return {
      'occasion': occasion,
      if (preferences.isNotEmpty) 'preferences': preferences,
      'location': ?loc,
      if (safeAnchors.isNotEmpty) 'anchorItemIds': safeAnchors,
      'excludedOutfits': safeExcluded,
      ...context.toJson(),
    };
  }

  @override
  Future<
    ({
      List<OutfitLook> outfits,
      String status,
      String? notice,
      List<String> understood,
      List<MissingItemAlert> missingItems,
    })
  >
  suggest({
    required PlannerContext context,
    required String occasion,
    required String preferences,
    List<String> anchorItemIds = const [],
    required List<List<String>> excluded,
  }) async {
    final response = await _api.postJson(
      '/api/outfit-suggestions',
      _suggestionBody(
        context,
        occasion,
        preferences,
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
    return (
      outfits: outfits,
      status: (response['status'] as String?) ?? 'ok',
      notice: response['notice'] as String?,
      understood: parseUnderstood(response['understood']),
      missingItems: parseMissingItems(response['missingItems']),
    );
  }

  @override
  Future<
    ({
      TravelPackingPlan plan,
      String status,
      List<String> understood,
      List<MissingItemAlert> missingItems,
    })
  >
  generateTravelPack({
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
    final safeDays = _filterDayAnchors(days, context.embeddableItemIds);

    final response = await _api.postJson(
      '/api/stylist-agent/travel-pack',
      {
        'destination': safeDest,
        'days': [for (final day in safeDays) day.toJson()],
        'concepts': cleanConcepts,
        if (safeNeeds.isNotEmpty) 'userNeeds': safeNeeds,
        'packingMode': safePackingMode,
        ...context.toJson(),
      },
      timeout: _travelTimeout,
    );

    final notesByDate = {for (final day in safeDays) dateKey(day.date): day.note};
    final plan = TravelPackingPlan.fromBackendJson(
      response,
      fallbackDestination: safeDest,
      concepts: cleanConcepts,
      userNeeds: safeNeeds.isEmpty ? null : safeNeeds,
      notesByDate: notesByDate,
      packingMode: safePackingMode,
    );
    return (
      plan: plan,
      status: (response['status'] as String?) ?? 'ok',
      understood: parseUnderstood(response['understood']),
      missingItems: parseMissingItems(response['missingItems']),
    );
  }

  @override
  Future<
    ({
      WeeklyDayPlan? day,
      List<AgentStepTrace> agentSteps,
      String status,
      String? notice,
      List<String> understood,
      List<MissingItemAlert> missingItems,
    })
  >
  swapTravelDay({
    required PlannerContext context,
    required TravelPackingPlan plan,
    required int dayIndex,
  }) async {
    final target = plan.days[dayIndex];
    final validIds = context.itemIds;
    final embeddableIds = context.embeddableItemIds;
    final currentItemIds = target.itemIds
        .where(validIds.contains)
        .toList(growable: false);
    final preferredPackedItemIds = plan.packedItemIds
        .where(validIds.contains)
        .take(30)
        .toList(growable: false);
    final excludedOutfits = _filterExcluded(
      target.skippedOutfits,
      embeddableIds,
      maxEntries: WeeklyDayPlan.maxSkipped,
    );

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
        'currentItemIds': currentItemIds.isNotEmpty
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

    return (
      day: day,
      agentSteps: steps,
      status: (response['status'] as String?) ?? 'ok',
      notice: notice,
      understood: parseUnderstood(response['understood']),
      missingItems: parseMissingItems(response['missingItems']),
    );
  }
}
