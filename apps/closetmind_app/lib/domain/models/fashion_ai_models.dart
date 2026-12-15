import 'package:flutter/foundation.dart';

import 'garment_item.dart';

const List<String> canonicalLifeTags = [
  'mini_short',
  'midi_maxi',
  'cropped_or_open',
  'sheer_delicate',
  'modest_covered',
  'structured_tailored',
  'lounge_street_hoodie',
  'active_sportswear',
  'dressy_statement',
  'easy_layering',
  'rain_friendly',
  'rain_sensitive',
  'breathable_hot',
  'wind_cold_shield',
  'sun_uv_shield',
  'walkable_comfort',
  'high_heels',
  'open_toe_beach',
  'closed_toe_formal',
  'menswear',
  'womenswear',
  'unisex',
];

final Set<String> _canonicalLifeTagSet = canonicalLifeTags.toSet();

@immutable
class MissingItemAlert {
  const MissingItemAlert({
    required this.targetCategory,
    required this.reason,
    this.suggestedQueryEn = '',
  });

  final String targetCategory;
  final String reason;
  final String suggestedQueryEn;
}

@immutable
class GarmentEmbeddingPatch {
  const GarmentEmbeddingPatch({
    required this.enLabel,
    required this.lifeTags,
    required this.embeddingInt8Base64,
    required this.scale,
    required this.embeddingModelVersion,
  });

  final String? enLabel;
  final List<String>? lifeTags;
  final String? embeddingInt8Base64;
  final double? scale;
  final String? embeddingModelVersion;
}

@immutable
class GarmentSemanticSnapshot {
  const GarmentSemanticSnapshot({
    required this.name,
    required this.category,
    required this.subcategory,
    required this.colors,
    required this.pattern,
    required this.fit,
    required this.formality,
    required this.weatherWeight,
    required this.details,
    required this.styleTags,
  });

  factory GarmentSemanticSnapshot.fromGarment(GarmentItem item) {
    return GarmentSemanticSnapshot(
      name: item.name,
      category: item.category,
      subcategory: item.subcategory,
      colors: item.colors,
      pattern: item.pattern,
      fit: item.fit,
      formality: item.formality,
      weatherWeight: item.weatherWeight,
      details: item.details,
      styleTags: item.styleTags,
    );
  }

  final String name;
  final String category;
  final String? subcategory;
  final List<String> colors;
  final String? pattern;
  final String? fit;
  final String? formality;
  final String? weatherWeight;
  final List<String> details;
  final List<String> styleTags;
}

bool isEmbeddableCategory(String category) {
  final normalized = category.trim().toLowerCase();
  return normalized.isNotEmpty &&
      normalized != 'accessory' &&
      normalized != 'unknown';
}

bool isValidEmbedScale(Object? raw) {
  if (raw is! num) return false;
  final value = raw.toDouble();
  return value.isFinite && value > 0 && value <= 1000;
}

String? sanitizeEnLabel(Object? raw) {
  if (raw is! String) return null;
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return null;
  return trimmed.length <= 400 ? trimmed : trimmed.substring(0, 400);
}

List<String> sanitizeLifeTags(Object? raw) {
  if (raw is! List) return const [];
  final out = <String>[];
  final seen = <String>{};
  for (final entry in raw) {
    if (entry is! String) continue;
    final tag = entry.trim().toLowerCase();
    if (tag.isEmpty ||
        !_canonicalLifeTagSet.contains(tag) ||
        seen.contains(tag)) {
      continue;
    }
    seen.add(tag);
    out.add(tag);
    if (out.length >= 22) break;
  }
  return List<String>.unmodifiable(out);
}

List<String> parseUnderstood(Object? raw) {
  if (raw is! List) return const [];
  final out = <String>[];
  final seen = <String>{};
  for (final entry in raw) {
    if (entry is! String) continue;
    final clean = entry.trim();
    if (clean.isEmpty) continue;
    final key = clean.toLowerCase();
    if (seen.contains(key)) continue;
    seen.add(key);
    out.add(clean.length <= 80 ? clean : clean.substring(0, 80));
    if (out.length >= 6) break;
  }
  return List<String>.unmodifiable(out);
}

List<MissingItemAlert> parseMissingItems(Object? raw) {
  if (raw is! List) return const [];
  final out = <MissingItemAlert>[];
  for (final entry in raw) {
    if (entry is! Map) continue;
    final targetCategory =
        (entry['targetCategory'] as String?)?.trim().toLowerCase() ?? '';
    final reason = (entry['reason'] as String?)?.trim() ?? '';
    final suggestedQueryEn =
        (entry['suggestedQueryEn'] as String?)?.trim() ?? '';
    if (targetCategory.isEmpty || reason.isEmpty) continue;
    out.add(
      MissingItemAlert(
        targetCategory: targetCategory,
        reason: reason,
        suggestedQueryEn: suggestedQueryEn,
      ),
    );
    if (out.length >= 6) break;
  }
  return List<MissingItemAlert>.unmodifiable(out);
}

bool isExhaustedStatus(Object? status) {
  return status == 'exhausted' || status == 'session_limit_reached';
}

String _normStr(String? value) => (value ?? '').trim().toLowerCase();

List<String> _normSortedList(List<String> items) {
  final unique = items
      .map((e) => e.trim().toLowerCase())
      .where((e) => e.isNotEmpty)
      .toSet()
      .toList();
  unique.sort();
  return unique;
}

bool _sameNormalizedList(List<String> a, List<String> b) {
  final left = _normSortedList(a);
  final right = _normSortedList(b);
  if (left.length != right.length) return false;
  for (var i = 0; i < left.length; i++) {
    if (left[i] != right[i]) return false;
  }
  return true;
}

bool hasSemanticGarmentChanged(
  GarmentSemanticSnapshot a,
  GarmentSemanticSnapshot b,
) {
  return _normStr(a.name) != _normStr(b.name) ||
      _normStr(a.category) != _normStr(b.category) ||
      _normStr(a.subcategory) != _normStr(b.subcategory) ||
      _normStr(a.pattern) != _normStr(b.pattern) ||
      _normStr(a.fit) != _normStr(b.fit) ||
      _normStr(a.formality) != _normStr(b.formality) ||
      _normStr(a.weatherWeight) != _normStr(b.weatherWeight) ||
      !_sameNormalizedList(a.colors, b.colors) ||
      !_sameNormalizedList(a.details, b.details) ||
      !_sameNormalizedList(a.styleTags, b.styleTags);
}

bool shouldReembedGarment(
  GarmentItem previous,
  GarmentSemanticSnapshot next, {
  required bool replaceImage,
}) {
  if (previous.isSample || !isEmbeddableCategory(next.category)) {
    return false;
  }
  if (replaceImage) return true;
  if (previous.embeddingInt8Base64 == null ||
      previous.embeddingInt8Base64!.isEmpty ||
      !isValidEmbedScale(previous.scale)) {
    return true;
  }
  return hasSemanticGarmentChanged(
    GarmentSemanticSnapshot.fromGarment(previous),
    next,
  );
}
