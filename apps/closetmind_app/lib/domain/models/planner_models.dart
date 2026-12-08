import 'package:flutter/foundation.dart';

/// Thành phố dùng cho Open-Meteo (không cần GPS).
@immutable
class CityOption {
  const CityOption(this.id, this.label, this.latitude, this.longitude);

  final String id;
  final String label;
  final double latitude;
  final double longitude;
}

/// Danh mục tĩnh của màn Lịch tuần: 6 preset Fashion Playbook + thành phố.
class PlannerCatalog {
  const PlannerCatalog._();

  static const String defaultPreset = 'auto';
  static const String defaultCityId = 'hcm';
  static const String noWeatherCityId = 'none';
  static const String defaultGenderPreference = 'any';

  static const Map<String, String> genderPreferences = {
    'any': 'Mọi kiểu',
    'men': 'Đồ nam',
    'women': 'Đồ nữ',
  };

  /// Đúng 6 key của `FashionPlaybook.json` phía Backend.
  static const Map<String, String> stylePresets = {
    'auto': 'Tự động theo tủ',
    'minimalist': 'Tối giản',
    'smart_casual': 'Thanh lịch linh hoạt',
    'korean_soft': 'Hàn Quốc nhẹ nhàng',
    'streetwear': 'Đường phố năng động',
    'old_money': 'Cổ điển tinh tế',
  };

  static const List<CityOption> cities = [
    CityOption('hcm', 'TP. Hồ Chí Minh', 10.7769, 106.7009),
    CityOption('hanoi', 'Hà Nội', 21.0285, 105.8542),
    CityOption('danang', 'Đà Nẵng', 16.0544, 108.2022),
    CityOption('dalat', 'Đà Lạt', 11.9404, 108.4583),
    CityOption('cantho', 'Cần Thơ', 10.0452, 105.7469),
    CityOption('haiphong', 'Hải Phòng', 20.8449, 106.6881),
    CityOption('hue', 'Huế', 16.4637, 107.5909),
    CityOption('nhatrang', 'Nha Trang', 12.2388, 109.1967),
  ];

  /// `null` nghĩa là "Không dùng thời tiết".
  static CityOption? cityById(String id) {
    for (final city in cities) {
      if (city.id == id) return city;
    }
    return null;
  }

  static String cityLabel(String id) =>
      id == noWeatherCityId ? 'Không dùng thời tiết' : (cityById(id)?.label ?? 'TP. Hồ Chí Minh');

  static String presetLabel(String key) => stylePresets[key] ?? stylePresets[defaultPreset]!;

  static String genderPreferenceLabel(String key) =>
      genderPreferences[key] ?? genderPreferences[defaultGenderPreference]!;
}

List<String> _strings(Object? raw) {
  if (raw is! List) return const [];
  return raw.whereType<String>().map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
}

List<String> _distinct(Iterable<String> ids) => ids.toSet().toList();

bool sameIdSet(Iterable<String> a, Iterable<String> b) {
  final sa = a.toSet();
  final sb = b.toSet();
  return sa.length == sb.length && sa.containsAll(sb);
}

/// Key ổn định của một bộ đồ (không phụ thuộc thứ tự món).
String outfitKey(Iterable<String> ids) => (_distinct(ids)..sort()).join('|');

String dateKey(DateTime date) {
  final y = date.year.toString().padLeft(4, '0');
  final m = date.month.toString().padLeft(2, '0');
  final d = date.day.toString().padLeft(2, '0');
  return '$y-$m-$d';
}

/// Style Memory lưu ở `users/{uid}/preferences/styleMemory`, giới hạn khớp DTO Backend.
@immutable
class StyleMemory {
  const StyleMemory({
    this.stylePreset = PlannerCatalog.defaultPreset,
    this.cityId = PlannerCatalog.defaultCityId,
    this.genderPreference = PlannerCatalog.defaultGenderPreference,
    this.likedOutfits = const [],
    this.preferredColors = const [],
    this.preferredStyleTags = const [],
    this.avoidedItemIds = const [],
  });

  static const int maxLikedOutfits = 10;
  static const int maxColors = 5;
  static const int maxTags = 10;
  static const int maxTagLength = 40;
  static const int maxAvoided = 20;

  static const Set<String> _colorCodes = {
    'black', 'white', 'gray', 'beige', 'brown', 'red', 'orange',
    'yellow', 'green', 'blue', 'purple', 'pink',
  };

  final String stylePreset;
  final String cityId;
  final String genderPreference;

  /// Mới nhất ở đầu danh sách; mỗi bộ 2–6 ID.
  final List<List<String>> likedOutfits;
  final List<String> preferredColors;
  final List<String> preferredStyleTags;
  final List<String> avoidedItemIds;

  bool isLiked(Iterable<String> ids) => likedOutfits.any((e) => sameIdSet(e, ids));

  StyleMemory copyWith({
    String? stylePreset,
    String? cityId,
    String? genderPreference,
    List<List<String>>? likedOutfits,
    List<String>? preferredColors,
    List<String>? preferredStyleTags,
    List<String>? avoidedItemIds,
  }) {
    return StyleMemory(
      stylePreset: stylePreset ?? this.stylePreset,
      cityId: cityId ?? this.cityId,
      genderPreference: genderPreference ?? this.genderPreference,
      likedOutfits: likedOutfits ?? this.likedOutfits,
      preferredColors: preferredColors ?? this.preferredColors,
      preferredStyleTags: preferredStyleTags ?? this.preferredStyleTags,
      avoidedItemIds: avoidedItemIds ?? this.avoidedItemIds,
    );
  }

  /// Đưa về đúng giới hạn Backend và loại ID món đã bị xóa khỏi tủ.
  StyleMemory sanitized(Set<String> validItemIds) {
    final liked = <List<String>>[];
    for (final raw in likedOutfits) {
      final ids = _distinct(raw);
      if (ids.length < 2 || ids.length > 6 || !ids.every(validItemIds.contains)) continue;
      if (liked.any((e) => sameIdSet(e, ids))) continue;
      liked.add(ids);
      if (liked.length == maxLikedOutfits) break;
    }
    final tags = _distinct(
      preferredStyleTags.map((e) => e.trim()).where((e) => e.isNotEmpty && e.length <= maxTagLength),
    );
    return StyleMemory(
      stylePreset: PlannerCatalog.stylePresets.containsKey(stylePreset)
          ? stylePreset
          : PlannerCatalog.defaultPreset,
      cityId: cityId == PlannerCatalog.noWeatherCityId || PlannerCatalog.cityById(cityId) != null
          ? cityId
          : PlannerCatalog.defaultCityId,
      genderPreference: PlannerCatalog.genderPreferences.containsKey(genderPreference)
          ? genderPreference
          : PlannerCatalog.defaultGenderPreference,
      likedOutfits: liked,
      preferredColors: _distinct(preferredColors.where(_colorCodes.contains)).take(maxColors).toList(),
      preferredStyleTags: tags.take(maxTags).toList(),
      avoidedItemIds: _distinct(avoidedItemIds.where(validItemIds.contains)).take(maxAvoided).toList(),
    );
  }

  /// Phần `styleMemory` gửi lên Backend (stylePreset gửi riêng).
  Map<String, dynamic> toRequestJson(Set<String> validItemIds) {
    final clean = sanitized(validItemIds);
    return {
      'likedOutfits': clean.likedOutfits,
      'preferredStyleTags': clean.preferredStyleTags,
      'preferredColors': clean.preferredColors,
      'avoidedItemIds': clean.avoidedItemIds,
      'genderPreference': clean.genderPreference,
    };
  }

  // Firestore không hỗ trợ mảng lồng mảng nên mỗi bộ đồ được bọc trong map {ids}.
  Map<String, dynamic> toMap() => {
    'stylePreset': stylePreset,
    'cityId': cityId,
    'genderPreference': genderPreference,
    'likedOutfits': [
      for (final ids in likedOutfits) {'ids': ids},
    ],
    'preferredColors': preferredColors,
    'preferredStyleTags': preferredStyleTags,
    'avoidedItemIds': avoidedItemIds,
  };

  factory StyleMemory.fromMap(Map<String, dynamic>? map) {
    if (map == null) return const StyleMemory();
    final liked = <List<String>>[];
    final rawLiked = map['likedOutfits'];
    if (rawLiked is List) {
      for (final entry in rawLiked) {
        if (entry is Map) liked.add(_strings(entry['ids']));
      }
    }
    return StyleMemory(
      stylePreset: (map['stylePreset'] as String?) ?? PlannerCatalog.defaultPreset,
      cityId: (map['cityId'] as String?) ?? PlannerCatalog.defaultCityId,
      genderPreference: (map['genderPreference'] as String?) ?? PlannerCatalog.defaultGenderPreference,
      likedOutfits: liked,
      preferredColors: _strings(map['preferredColors']),
      preferredStyleTags: _strings(map['preferredStyleTags']),
      avoidedItemIds: _strings(map['avoidedItemIds']),
    );
  }
}

@immutable
class DailyWeather {
  const DailyWeather({
    required this.tempMinC,
    required this.tempMaxC,
    required this.conditionCode,
    required this.conditionVi,
    this.precipitationProbability,
    this.apparentTempMinC,
    this.apparentTempMaxC,
    this.windSpeedMaxKmh,
    this.uvIndexMax,
  });

  final double tempMinC;
  final double tempMaxC;
  final int? precipitationProbability;
  final String conditionCode;
  final String conditionVi;
  final double? apparentTempMinC;
  final double? apparentTempMaxC;
  final double? windSpeedMaxKmh;
  final double? uvIndexMax;

  String get rangeText => '${tempMinC.round()}–${tempMaxC.round()}°';

  String? get detailLine {
    final parts = <String>[];
    if (apparentTempMinC != null &&
        apparentTempMaxC != null &&
        ((apparentTempMinC! - tempMinC).abs() >= 2 ||
            (apparentTempMaxC! - tempMaxC).abs() >= 2)) {
      parts.add('Cảm giác ${apparentTempMinC!.round()}–${apparentTempMaxC!.round()}°');
    }
    if (windSpeedMaxKmh != null && windSpeedMaxKmh! >= 10) {
      parts.add('Gió ${windSpeedMaxKmh!.round()} km/h');
    }
    if (uvIndexMax != null && uvIndexMax! >= 3) {
      parts.add('UV ${uvIndexMax!.round()}');
    }
    return parts.isEmpty ? null : parts.join(' · ');
  }

  Map<String, dynamic> toMap() => {
    'tempMinC': tempMinC,
    'tempMaxC': tempMaxC,
    'precipitationProbability': precipitationProbability,
    'conditionCode': conditionCode,
    'conditionVi': conditionVi,
    'apparentTempMinC': ?apparentTempMinC,
    'apparentTempMaxC': ?apparentTempMaxC,
    'windSpeedMaxKmh': ?windSpeedMaxKmh,
    'uvIndexMax': ?uvIndexMax,
  };

  static DailyWeather? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final min = (raw['tempMinC'] as num?)?.toDouble();
    final max = (raw['tempMaxC'] as num?)?.toDouble();
    if (min == null || max == null) return null;
    return DailyWeather(
      tempMinC: min,
      tempMaxC: max,
      precipitationProbability: (raw['precipitationProbability'] as num?)?.toInt(),
      conditionCode: (raw['conditionCode'] as String?) ?? '',
      conditionVi: (raw['conditionVi'] as String?) ?? '',
      apparentTempMinC: (raw['apparentTempMinC'] as num?)?.toDouble(),
      apparentTempMaxC: (raw['apparentTempMaxC'] as num?)?.toDouble(),
      windSpeedMaxKmh: (raw['windSpeedMaxKmh'] as num?)?.toDouble(),
      uvIndexMax: (raw['uvIndexMax'] as num?)?.toDouble(),
    );
  }
}

/// Một bộ đồ do AI gợi ý (dùng cho Phối nhanh và là phần lõi của một ngày trong lịch).
@immutable
class OutfitLook {
  const OutfitLook({
    required this.itemIds,
    this.explanation = '',
    this.styleBadges = const [],
  });

  final List<String> itemIds;
  final String explanation;
  final List<String> styleBadges;

  factory OutfitLook.fromJson(Map<String, dynamic> json) => OutfitLook(
    itemIds: _strings(json['itemIds']),
    explanation: (json['explanation'] as String?)?.trim() ?? '',
    styleBadges: _strings(json['styleBadges']),
  );
}

/// Một ngày trong lịch tuần, lưu ở `users/{uid}/weeklyPlans/current`.
@immutable
class WeeklyDayPlan {
  const WeeklyDayPlan({
    required this.date,
    required this.occasion,
    required this.look,
    this.note,
    this.weather,
    this.hasAdjacentRepeat = false,
    this.isManuallyEdited = false,
    this.skippedOutfits = const [],
    this.wornAt,
  });

  static const int maxSkipped = 10;

  /// `yyyy-MM-dd`.
  final String date;
  final String occasion;
  final String? note;
  final OutfitLook look;
  final DailyWeather? weather;
  final bool hasAdjacentRepeat;
  final bool isManuallyEdited;
  final List<List<String>> skippedOutfits;
  final DateTime? wornAt;

  List<String> get itemIds => look.itemIds;
  DateTime? get dateTime => DateTime.tryParse(date);

  WeeklyDayPlan copyWith({
    OutfitLook? look,
    DailyWeather? weather,
    bool? hasAdjacentRepeat,
    bool? isManuallyEdited,
    List<List<String>>? skippedOutfits,
    DateTime? wornAt,
    bool clearWornAt = false,
  }) {
    return WeeklyDayPlan(
      date: date,
      occasion: occasion,
      note: note,
      look: look ?? this.look,
      weather: weather ?? this.weather,
      hasAdjacentRepeat: hasAdjacentRepeat ?? this.hasAdjacentRepeat,
      isManuallyEdited: isManuallyEdited ?? this.isManuallyEdited,
      skippedOutfits: skippedOutfits ?? this.skippedOutfits,
      wornAt: clearWornAt ? null : (wornAt ?? this.wornAt),
    );
  }

  /// Trả `null` nếu bộ còn thiếu bất kỳ món nào đã bị xóa khỏi tủ (bộ thiếu món là bộ hỏng).
  WeeklyDayPlan? pruned(Set<String> validItemIds) {
    final ids = look.itemIds;
    if (ids.length < 2 || !ids.every(validItemIds.contains)) return null;
    return this;
  }

  factory WeeklyDayPlan.fromBackend(Map<String, dynamic> json, {String? note}) {
    return WeeklyDayPlan(
      date: (json['date'] as String?) ?? '',
      occasion: (json['occasion'] as String?) ?? 'casual',
      note: note,
      look: OutfitLook.fromJson(json),
      weather: DailyWeather.tryParse(json['weather']),
      hasAdjacentRepeat: json['hasAdjacentRepeat'] as bool? ?? false,
    );
  }

  Map<String, dynamic> toMap() => {
    'date': date,
    'occasion': occasion,
    'note': note,
    'itemIds': look.itemIds,
    'explanation': look.explanation,
    'styleBadges': look.styleBadges,
    'weather': weather?.toMap(),
    'hasAdjacentRepeat': hasAdjacentRepeat,
    'isManuallyEdited': isManuallyEdited,
    'skippedOutfits': [
      for (final ids in skippedOutfits) {'ids': ids},
    ],
    'wornAt': wornAt?.toIso8601String(),
  };

  factory WeeklyDayPlan.fromMap(Map<String, dynamic> map) {
    final skipped = <List<String>>[];
    final rawSkipped = map['skippedOutfits'];
    if (rawSkipped is List) {
      for (final entry in rawSkipped) {
        if (entry is Map) skipped.add(_strings(entry['ids']));
      }
    }
    return WeeklyDayPlan(
      date: (map['date'] as String?) ?? '',
      occasion: (map['occasion'] as String?) ?? 'casual',
      note: map['note'] as String?,
      look: OutfitLook.fromJson(map),
      weather: DailyWeather.tryParse(map['weather']),
      hasAdjacentRepeat: map['hasAdjacentRepeat'] as bool? ?? false,
      isManuallyEdited: map['isManuallyEdited'] as bool? ?? false,
      skippedOutfits: skipped,
      wornAt: DateTime.tryParse((map['wornAt'] as String?) ?? ''),
    );
  }
}

@immutable
class WeeklyPlan {
  const WeeklyPlan({required this.days, this.notice, required this.createdAt});

  final List<WeeklyDayPlan> days;
  final String? notice;
  final DateTime createdAt;

  WeeklyPlan copyWith({List<WeeklyDayPlan>? days, String? notice}) =>
      WeeklyPlan(days: days ?? this.days, notice: notice ?? this.notice, createdAt: createdAt);

  Map<String, dynamic> toMap() => {
    'days': [for (final day in days) day.toMap()],
    'notice': notice,
    'createdAt': createdAt.toIso8601String(),
  };

  static WeeklyPlan? tryParse(Map<String, dynamic>? map) {
    if (map == null) return null;
    final raw = map['days'];
    if (raw is! List) return null;
    final days = [
      for (final entry in raw)
        if (entry is Map<String, dynamic>) WeeklyDayPlan.fromMap(entry),
    ];
    if (days.isEmpty) return null;
    return WeeklyPlan(
      days: days,
      notice: map['notice'] as String?,
      createdAt: DateTime.tryParse((map['createdAt'] as String?) ?? '') ?? DateTime.now(),
    );
  }
}

/// Kết quả bước 1 `POST /api/outfit-suggestions/preferences`.
@immutable
class PreferenceAnalysis {
  const PreferenceAnalysis({
    required this.status,
    this.conditions = const [],
    this.softPreferences = '',
    this.issues = const [],
    this.confirmationToken,
  });

  final String status;
  final List<String> conditions;
  final String softPreferences;
  final List<String> issues;
  final String? confirmationToken;

  bool get needsClarification => status == 'needs_clarification' || confirmationToken == null;

  factory PreferenceAnalysis.fromJson(Map<String, dynamic> json) => PreferenceAnalysis(
    status: (json['status'] as String?) ?? '',
    conditions: _strings(json['conditions']),
    softPreferences: (json['softPreferences'] as String?)?.trim() ?? '',
    issues: _strings(json['issues']),
    confirmationToken: json['confirmationToken'] as String?,
  );
}

/// Dịp mặc và ghi chú riêng cho từng ngày khi cấu hình lịch tuần hoặc vali du lịch.
@immutable
class PlannerDayOverride {
  const PlannerDayOverride({
    this.occasion = 'casual',
    this.note = '',
    this.anchorItemIds = const [],
  });

  final String occasion;
  final String note;
  final List<String> anchorItemIds;

  PlannerDayOverride copyWith({
    String? occasion,
    String? note,
    List<String>? anchorItemIds,
  }) {
    return PlannerDayOverride(
      occasion: occasion ?? this.occasion,
      note: note ?? this.note,
      anchorItemIds: anchorItemIds ?? this.anchorItemIds,
    );
  }
}
