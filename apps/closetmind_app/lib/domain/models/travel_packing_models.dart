import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import 'garment_item.dart';
import 'planner_models.dart';

const List<String> kPopularTravelDestinations = [
  'Đà Lạt',
  'Hội An',
  'Phú Quốc',
  'Sa Pa',
  'Đà Nẵng',
  'Nha Trang',
  'Huế',
  'Hà Nội',
];

const List<String> kTravelConceptPresets = [
  'Cà phê gỗ Vintage',
  'Biển & Resort',
  'Phố cổ / Chùa chiền',
  'Khám phá năng động',
  'Thành thị tối giản',
];

const int kMaxPackingItems = 40;
const int kMaxPackingConcepts = 5;
const int kMaxPackingSources = 3;
const int kMaxPackingTips = 5;
const int kMaxAgentSteps = 6;
const String kDefaultPackingMode = 'balanced';

const Map<String, String> kTravelOccasionLabels = {
  'casual': 'Dạo chơi',
  'work': 'Công tác',
  'date': 'Ăn tối / Hẹn hò',
  'formal_event': 'Tiệc / Sự kiện',
  'active': 'Vận động / Trekking',
  'cultural': 'Chùa chiền / Văn hóa',
};

String normalizeTravelOccasion(String? code) =>
    code != null && kTravelOccasionLabels.containsKey(code) ? code : 'casual';

String travelOccasionLabel(String? code) =>
    kTravelOccasionLabels[code] ?? kTravelOccasionLabels['casual']!;

const Map<String, String> kPackingModes = {
  'minimal': 'Xách tay gọn nhẹ',
  'balanced': 'Cân bằng',
  'variety': 'Đa dạng chụp ảnh',
};

String packingModeLabel(String? mode) =>
    kPackingModes[mode] ?? kPackingModes[kDefaultPackingMode]!;

String normalizePackingMode(String? mode) =>
    mode != null && kPackingModes.containsKey(mode)
        ? mode
        : kDefaultPackingMode;

const Map<String, int> _kPackingCategoryOrder = {
  'outerwear': 0,
  'top': 1,
  'dress': 2,
  'pants': 3,
  'skirt': 4,
  'shoes': 5,
  'accessory': 6,
  'unknown': 7,
};

String _clampString(String value, int maxLen) =>
    value.length > maxLen ? value.substring(0, maxLen) : value;

String? _sanitizeNullableString(Object? raw, int maxLen) {
  if (raw is! String) return null;
  final trimmed = raw.trim();
  return trimmed.isEmpty ? null : _clampString(trimmed, maxLen);
}

double? _sanitizeDoubleInRange(Object? raw, double minVal, double maxVal) {
  if (raw is! num) return null;
  final value = raw.toDouble();
  if (!value.isFinite || value < minVal || value > maxVal) return null;
  return value;
}

List<String> _readDistinctStrings(
  Object? raw, {
  required int maxItems,
  int maxLen = 128,
}) {
  if (raw is! List) return const [];
  final seen = <String>{};
  final out = <String>[];
  for (final entry in raw) {
    if (entry is! String) continue;
    final trimmed = _clampString(entry.trim(), maxLen);
    if (trimmed.isEmpty || !seen.add(trimmed)) continue;
    out.add(trimmed);
    if (out.length >= maxItems) break;
  }
  return out;
}

@immutable
class DestinationSource {
  const DestinationSource({required this.title, required this.url});

  final String title;
  final String url;

  Map<String, dynamic> toMap() => {
    'title': _clampString(title.trim(), 120),
    'url': _clampString(url.trim(), 500),
  };

  static DestinationSource? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final title = _sanitizeNullableString(raw['title'], 120);
    final url = raw['url'] is String ? (raw['url'] as String).trim() : '';
    if (title == null ||
        url.length < 12 ||
        url.length > 500 ||
        !url.startsWith('https://')) {
      return null;
    }
    return DestinationSource(title: title, url: url);
  }
}

@immutable
class AgentStepTrace {
  const AgentStepTrace({
    required this.toolName,
    required this.titleVi,
    this.summaryVi = '',
    this.status = 'ok',
    this.latencyMs = 0,
  });

  final String toolName;
  final String titleVi;
  final String summaryVi;
  final String status;
  final int latencyMs;

  Map<String, dynamic> toMap() => {
    'toolName': _clampString(toolName.trim(), 60),
    'titleVi': _clampString(titleVi.trim(), 80),
    'summaryVi': _clampString(summaryVi.trim(), 200),
    'status': _clampString(status.trim().isEmpty ? 'ok' : status.trim(), 24),
    'latencyMs': max(0, latencyMs),
  };

  static AgentStepTrace? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final toolName = _sanitizeNullableString(raw['toolName'], 60);
    final titleVi = _sanitizeNullableString(raw['titleVi'], 80);
    if (toolName == null || titleVi == null) return null;
    final summaryVi = _sanitizeNullableString(raw['summaryVi'], 200) ?? '';
    final status = _sanitizeNullableString(raw['status'], 24) ?? 'ok';
    final rawLatency = raw['latencyMs'];
    final latencyMs = rawLatency is num && rawLatency.isFinite
        ? max(0, rawLatency.round())
        : 0;
    return AgentStepTrace(
      toolName: toolName,
      titleVi: titleVi,
      summaryVi: summaryVi,
      status: status,
      latencyMs: latencyMs,
    );
  }
}

@immutable
class DestinationTravelProfile {
  const DestinationTravelProfile({
    this.climateNuance = '',
    this.terrainAndFootwear = '',
    this.culturalDressCode,
    this.photoPalette = const [],
    this.essentialHints = const [],
  });

  final String climateNuance;
  final String terrainAndFootwear;
  final String? culturalDressCode;
  final List<String> photoPalette;
  final List<String> essentialHints;

  bool get isEmpty =>
      climateNuance.isEmpty &&
      terrainAndFootwear.isEmpty &&
      (culturalDressCode == null || culturalDressCode!.isEmpty) &&
      photoPalette.isEmpty &&
      essentialHints.isEmpty;

  Map<String, dynamic> toMap() => {
    'climateNuance': _clampString(climateNuance.trim(), 400),
    'terrainAndFootwear': _clampString(terrainAndFootwear.trim(), 400),
    'culturalDressCode': _sanitizeNullableString(culturalDressCode, 400),
    'photoPalette': _readDistinctStrings(photoPalette, maxItems: 8, maxLen: 60),
    'essentialHints': _readDistinctStrings(
      essentialHints,
      maxItems: 8,
      maxLen: 120,
    ),
  };

  static DestinationTravelProfile? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final profile = DestinationTravelProfile(
      climateNuance: _sanitizeNullableString(raw['climateNuance'], 400) ?? '',
      terrainAndFootwear:
          _sanitizeNullableString(raw['terrainAndFootwear'], 400) ?? '',
      culturalDressCode:
          _sanitizeNullableString(raw['culturalDressCode'], 400),
      photoPalette: _readDistinctStrings(
        raw['photoPalette'],
        maxItems: 8,
        maxLen: 60,
      ),
      essentialHints: _readDistinctStrings(
        raw['essentialHints'],
        maxItems: 8,
        maxLen: 120,
      ),
    );
    return profile.isEmpty ? null : profile;
  }
}

@immutable
class TravelPackingPlan {
  const TravelPackingPlan({
    required this.destination,
    this.country,
    this.latitude,
    this.longitude,
    this.vibeSummary = '',
    this.dressEtiquette,
    this.usedLiveSearch = false,
    this.sources = const [],
    this.concepts = const [],
    this.userNeeds,
    required this.days,
    this.packedItemIds = const [],
    this.checkedItemIds = const [],
    this.totalOutfitSlots = 0,
    this.savedItemCount = 0,
    this.packingTips = const [],
    this.agentSteps = const [],
    this.packingMode = kDefaultPackingMode,
    this.travelProfile,
    this.notice,
    required this.createdAt,
  });

  final String destination;
  final String? country;
  final double? latitude;
  final double? longitude;
  final String vibeSummary;
  final String? dressEtiquette;
  final bool usedLiveSearch;
  final List<DestinationSource> sources;
  final List<String> concepts;
  final String? userNeeds;
  final List<WeeklyDayPlan> days;
  final List<String> packedItemIds;
  final List<String> checkedItemIds;
  final int totalOutfitSlots;
  final int savedItemCount;
  final List<String> packingTips;
  final List<AgentStepTrace> agentSteps;
  final String packingMode;
  final DestinationTravelProfile? travelProfile;
  final String? notice;
  final DateTime createdAt;

  TravelPackingPlan copyWith({
    String? destination,
    String? country,
    double? latitude,
    double? longitude,
    String? vibeSummary,
    String? dressEtiquette,
    bool? usedLiveSearch,
    List<DestinationSource>? sources,
    List<String>? concepts,
    String? userNeeds,
    List<WeeklyDayPlan>? days,
    List<String>? packedItemIds,
    List<String>? checkedItemIds,
    int? totalOutfitSlots,
    int? savedItemCount,
    List<String>? packingTips,
    List<AgentStepTrace>? agentSteps,
    String? packingMode,
    DestinationTravelProfile? travelProfile,
    String? notice,
    DateTime? createdAt,
  }) {
    return TravelPackingPlan(
      destination: destination ?? this.destination,
      country: country ?? this.country,
      latitude: latitude ?? this.latitude,
      longitude: longitude ?? this.longitude,
      vibeSummary: vibeSummary ?? this.vibeSummary,
      dressEtiquette: dressEtiquette ?? this.dressEtiquette,
      usedLiveSearch: usedLiveSearch ?? this.usedLiveSearch,
      sources: sources ?? this.sources,
      concepts: concepts ?? this.concepts,
      userNeeds: userNeeds ?? this.userNeeds,
      days: days ?? this.days,
      packedItemIds: packedItemIds ?? this.packedItemIds,
      checkedItemIds: checkedItemIds ?? this.checkedItemIds,
      totalOutfitSlots: totalOutfitSlots ?? this.totalOutfitSlots,
      savedItemCount: savedItemCount ?? this.savedItemCount,
      packingTips: packingTips ?? this.packingTips,
      agentSteps: agentSteps ?? this.agentSteps,
      packingMode: packingMode ?? this.packingMode,
      travelProfile: travelProfile ?? this.travelProfile,
      notice: notice ?? this.notice,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  /// Emits all 20 exact allowed/required keys matching `isValidPackingPlan` in `firestore.rules`.
  Map<String, dynamic> toFirestoreMap({Timestamp? updatedAt}) {
    final cleanDestination = _clampString(
      destination.trim().isEmpty ? 'Chuyến đi' : destination.trim(),
      120,
    );
    final cleanVibe = _clampString(vibeSummary.trim(), 500);
    final cleanPacked = _readDistinctStrings(
      packedItemIds,
      maxItems: kMaxPackingItems,
    );
    final packedSet = cleanPacked.toSet();
    final cleanChecked = _readDistinctStrings(
      checkedItemIds,
      maxItems: kMaxPackingItems,
    ).where(packedSet.contains).toList(growable: false);

    final seenUrls = <String>{};
    final cleanSources = <Map<String, dynamic>>[];
    for (final source in sources) {
      final parsed = DestinationSource.tryParse(source.toMap());
      if (parsed == null || !seenUrls.add(parsed.url)) continue;
      cleanSources.add(parsed.toMap());
      if (cleanSources.length >= kMaxPackingSources) break;
    }

    final cleanSteps = <Map<String, dynamic>>[];
    for (final step in agentSteps) {
      final parsed = AgentStepTrace.tryParse(step.toMap());
      if (parsed == null) continue;
      cleanSteps.add(parsed.toMap());
      if (cleanSteps.length >= kMaxAgentSteps) break;
    }

    final isoCreated = _clampString(createdAt.toIso8601String(), 64);

    return {
      'destination': cleanDestination,
      'country': _sanitizeNullableString(country, 80),
      'latitude': _sanitizeDoubleInRange(latitude, -90, 90),
      'longitude': _sanitizeDoubleInRange(longitude, -180, 180),
      'vibeSummary': cleanVibe,
      'dressEtiquette': _sanitizeNullableString(dressEtiquette, 300),
      'usedLiveSearch': usedLiveSearch,
      'sources': cleanSources,
      'concepts': _readDistinctStrings(
        concepts,
        maxItems: kMaxPackingConcepts,
        maxLen: 40,
      ),
      'userNeeds': _sanitizeNullableString(userNeeds, 240),
      'days': [for (final day in days.take(7)) day.toMap()],
      'packedItemIds': cleanPacked,
      'checkedItemIds': cleanChecked,
      'totalOutfitSlots': totalOutfitSlots.clamp(0, 100),
      'savedItemCount': savedItemCount.clamp(0, 100),
      'packingTips': _readDistinctStrings(
        packingTips,
        maxItems: kMaxPackingTips,
        maxLen: 240,
      ),
      'agentSteps': cleanSteps,
      'packingMode': normalizePackingMode(packingMode),
      'travelProfile': travelProfile?.toMap(),
      'notice': _sanitizeNullableString(notice, 1000),
      'createdAt': isoCreated.length >= 10
          ? isoCreated
          : DateTime.now().toIso8601String(),
      'updatedAt': updatedAt ?? Timestamp.now(),
    };
  }

  static TravelPackingPlan? tryParseFirestore(Map<String, dynamic>? map) {
    if (map == null) return null;
    final rawDays = map['days'];
    if (rawDays is! List) return null;

    final days = <WeeklyDayPlan>[];
    for (final entry in rawDays) {
      if (entry is Map) {
        days.add(WeeklyDayPlan.fromMap(Map<String, dynamic>.from(entry)));
      }
    }
    if (days.isEmpty) return null;

    final destination = _sanitizeNullableString(map['destination'], 120);
    if (destination == null) return null;

    final packedItemIds = _readDistinctStrings(
      map['packedItemIds'],
      maxItems: kMaxPackingItems,
    );
    final packedSet = packedItemIds.toSet();
    final checkedItemIds = _readDistinctStrings(
      map['checkedItemIds'],
      maxItems: kMaxPackingItems,
    ).where(packedSet.contains).toList(growable: false);

    final rawSources = map['sources'];
    final sources = <DestinationSource>[];
    final seenUrls = <String>{};
    if (rawSources is List) {
      for (final entry in rawSources) {
        final parsed = DestinationSource.tryParse(entry);
        if (parsed == null || !seenUrls.add(parsed.url)) continue;
        sources.add(parsed);
        if (sources.length >= kMaxPackingSources) break;
      }
    }

    final rawSteps = map['agentSteps'];
    final agentSteps = <AgentStepTrace>[];
    if (rawSteps is List) {
      for (final entry in rawSteps) {
        final parsed = AgentStepTrace.tryParse(entry);
        if (parsed == null) continue;
        agentSteps.add(parsed);
        if (agentSteps.length >= kMaxAgentSteps) break;
      }
    }

    final rawSlots = map['totalOutfitSlots'];
    final totalOutfitSlots = rawSlots is num && rawSlots.isFinite
        ? rawSlots.toInt().clamp(0, 100)
        : 0;
    final rawSaved = map['savedItemCount'];
    final savedItemCount = rawSaved is num && rawSaved.isFinite
        ? rawSaved.toInt().clamp(0, 100)
        : 0;

    return TravelPackingPlan(
      destination: destination,
      country: _sanitizeNullableString(map['country'], 80),
      latitude: _sanitizeDoubleInRange(map['latitude'], -90, 90),
      longitude: _sanitizeDoubleInRange(map['longitude'], -180, 180),
      vibeSummary: _sanitizeNullableString(map['vibeSummary'], 500) ?? '',
      dressEtiquette: _sanitizeNullableString(map['dressEtiquette'], 300),
      usedLiveSearch: map['usedLiveSearch'] == true,
      sources: sources,
      concepts: _readDistinctStrings(
        map['concepts'],
        maxItems: kMaxPackingConcepts,
        maxLen: 40,
      ),
      userNeeds: _sanitizeNullableString(map['userNeeds'], 240),
      days: days,
      packedItemIds: packedItemIds,
      checkedItemIds: checkedItemIds,
      totalOutfitSlots: totalOutfitSlots,
      savedItemCount: savedItemCount,
      packingTips: _readDistinctStrings(
        map['packingTips'],
        maxItems: kMaxPackingTips,
        maxLen: 240,
      ),
      agentSteps: agentSteps,
      packingMode: normalizePackingMode(map['packingMode'] as String?),
      travelProfile: DestinationTravelProfile.tryParse(map['travelProfile']),
      notice: _sanitizeNullableString(map['notice'], 1000),
      createdAt:
          DateTime.tryParse((map['createdAt'] as String?)?.trim() ?? '') ??
          DateTime.now(),
    );
  }

  static TravelPackingPlan fromBackendJson(
    Map<String, dynamic> json, {
    required String fallbackDestination,
    required List<String> concepts,
    required String? userNeeds,
    required Map<String, String?> notesByDate,
    String packingMode = kDefaultPackingMode,
  }) {
    final dest = json['destination'] is Map
        ? Map<String, dynamic>.from(json['destination'] as Map)
        : const <String, dynamic>{};
    final coords = dest['coordinates'] is Map
        ? Map<String, dynamic>.from(dest['coordinates'] as Map)
        : null;
    final summary = json['packingSummary'] is Map
        ? Map<String, dynamic>.from(json['packingSummary'] as Map)
        : const <String, dynamic>{};

    final rawDays = json['days'];
    final days = <WeeklyDayPlan>[];
    if (rawDays is List) {
      for (final entry in rawDays) {
        if (entry is Map) {
          final dayMap = Map<String, dynamic>.from(entry);
          final dateStr = (dayMap['date'] as String?) ?? '';
          days.add(
            WeeklyDayPlan.fromBackend(dayMap, note: notesByDate[dateStr]),
          );
        }
      }
    }

    final resolvedDest =
        _sanitizeNullableString(dest['resolvedName'], 120) ??
        _clampString(fallbackDestination.trim(), 120);

    final rawSources = dest['sources'];
    final sources = <DestinationSource>[];
    final seenUrls = <String>{};
    if (rawSources is List) {
      for (final entry in rawSources) {
        final parsed = DestinationSource.tryParse(entry);
        if (parsed == null || !seenUrls.add(parsed.url)) continue;
        sources.add(parsed);
        if (sources.length >= kMaxPackingSources) break;
      }
    }

    final rawSteps = json['agentSteps'];
    final agentSteps = <AgentStepTrace>[];
    if (rawSteps is List) {
      for (final entry in rawSteps) {
        final parsed = AgentStepTrace.tryParse(entry);
        if (parsed == null) continue;
        agentSteps.add(parsed);
        if (agentSteps.length >= kMaxAgentSteps) break;
      }
    }

    final rawSlots = summary['totalOutfitSlots'];
    final totalOutfitSlots = rawSlots is num && rawSlots.isFinite
        ? max(0, rawSlots.toInt()).clamp(0, 100)
        : 0;
    final rawSaved = summary['savedItemCount'];
    final savedItemCount = rawSaved is num && rawSaved.isFinite
        ? max(0, rawSaved.toInt()).clamp(0, 100)
        : 0;

    return TravelPackingPlan(
      destination: resolvedDest.isEmpty ? 'Chuyến đi' : resolvedDest,
      country: _sanitizeNullableString(dest['country'], 80),
      latitude: _sanitizeDoubleInRange(coords?['latitude'], -90, 90),
      longitude: _sanitizeDoubleInRange(coords?['longitude'], -180, 180),
      vibeSummary: _sanitizeNullableString(dest['vibeSummary'], 500) ?? '',
      dressEtiquette: _sanitizeNullableString(dest['dressEtiquette'], 300),
      usedLiveSearch: dest['usedLiveSearch'] == true,
      sources: sources,
      concepts: _readDistinctStrings(
        concepts,
        maxItems: kMaxPackingConcepts,
        maxLen: 40,
      ),
      userNeeds: _sanitizeNullableString(userNeeds, 240),
      days: days,
      packedItemIds: _readDistinctStrings(
        summary['packedItemIds'],
        maxItems: kMaxPackingItems,
      ),
      checkedItemIds: const [],
      totalOutfitSlots: totalOutfitSlots,
      savedItemCount: savedItemCount,
      packingTips: _readDistinctStrings(
        summary['packingTips'],
        maxItems: kMaxPackingTips,
        maxLen: 240,
      ),
      agentSteps: agentSteps,
      packingMode: normalizePackingMode(packingMode),
      travelProfile: DestinationTravelProfile.tryParse(dest['travelProfile']),
      notice: _sanitizeNullableString(json['notice'], 1000),
      createdAt: DateTime.now(),
    );
  }
}

({
  List<String> packedItemIds,
  List<String> checkedItemIds,
  int totalOutfitSlots,
  int savedItemCount,
  Map<String, int> wearDaysById,
})
recomputePackingStats({
  required List<WeeklyDayPlan> days,
  required List<String> checkedItemIds,
  required Map<String, GarmentItem> itemsById,
}) {
  final wearDaysById = <String, int>{};
  var totalOutfitSlots = 0;

  for (final day in days) {
    totalOutfitSlots += day.look.itemIds.length;
    final daySeen = <String>{};
    for (final id in day.look.itemIds) {
      if (id.isEmpty || !daySeen.add(id)) continue;
      wearDaysById[id] = (wearDaysById[id] ?? 0) + 1;
    }
  }

  final sortedIds = wearDaysById.keys.toList()
    ..sort((a, b) {
      final catA = itemsById[a]?.category ?? 'unknown';
      final catB = itemsById[b]?.category ?? 'unknown';
      final rankA = _kPackingCategoryOrder[catA] ?? 99;
      final rankB = _kPackingCategoryOrder[catB] ?? 99;
      if (rankA != rankB) return rankA.compareTo(rankB);
      final wearDiff = (wearDaysById[b] ?? 0) - (wearDaysById[a] ?? 0);
      if (wearDiff != 0) return wearDiff;
      return a.compareTo(b);
    });

  final packedItemIds = sortedIds
      .take(kMaxPackingItems)
      .toList(growable: false);
  final packedSet = packedItemIds.toSet();
  final nextChecked = _readDistinctStrings(
    checkedItemIds,
    maxItems: kMaxPackingItems,
  ).where(packedSet.contains).toList(growable: false);
  final savedItemCount = max(0, totalOutfitSlots - packedItemIds.length);

  return (
    packedItemIds: packedItemIds,
    checkedItemIds: nextChecked,
    totalOutfitSlots: totalOutfitSlots,
    savedItemCount: savedItemCount,
    wearDaysById: wearDaysById,
  );
}
