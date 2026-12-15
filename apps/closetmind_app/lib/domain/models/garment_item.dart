import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import 'fashion_ai_models.dart';

/// Core wardrobe item model aligned with Backend .NET 10 `OutfitItem`
/// and Firestore `users/{uid}/garments/{id}` documents.
@immutable
class GarmentItem {
  const GarmentItem({
    required this.id,
    required this.name,
    required this.category,
    this.subcategory,
    this.colors = const [],
    this.pattern,
    this.fit,
    this.formality,
    this.weatherWeight,
    this.details = const [],
    this.styleTags = const [],
    this.occasions = const [],
    this.imageUrl,
    this.imagePublicId,
    this.localAssetPath,
    this.isFavorite = false,
    this.isSample = false,
    this.wearCount = 0,
    this.lastWornAt,
    this.price,
    this.enLabel,
    this.lifeTags,
    this.embeddingInt8Base64,
    this.scale,
    this.embeddingModelVersion,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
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
  final List<String> occasions;
  final String? imageUrl;
  final String? imagePublicId;
  final String? localAssetPath;
  final bool isFavorite;
  final bool isSample;
  final int wearCount;
  final DateTime? lastWornAt;
  final int? price;
  final String? enLabel;
  final List<String>? lifeTags;
  final String? embeddingInt8Base64;
  final double? scale;
  final String? embeddingModelVersion;
  final DateTime createdAt;
  final DateTime updatedAt;

  /// Serializes strictly to the .NET 10 `OutfitItem` request contract.
  Map<String, dynamic> toBackendOutfitItemJson() {
    final cleanEnLabel = sanitizeEnLabel(enLabel);
    final cleanLifeTags = sanitizeLifeTags(lifeTags);
    final vec = embeddingInt8Base64;
    final hasVec = vec != null && vec.isNotEmpty && vec.length <= 2048;

    return {
      'itemId': id,
      'name': name,
      'category': category,
      'subcategory': subcategory,
      'colors': colors.take(5).toList(growable: false),
      'pattern': pattern,
      'fit': fit,
      'formality': formality,
      'weatherWeight': weatherWeight,
      'details': details.take(6).toList(growable: false),
      'styleTags': styleTags.take(5).toList(growable: false),
      'occasions': occasions.take(7).toList(growable: false),
      'isFavorite': isFavorite,
      'wearCount': wearCount,
      if (lastWornAt != null) 'lastWornAt': lastWornAt!.toUtc().toIso8601String(),
      'enLabel': ?cleanEnLabel,
      if (cleanLifeTags.isNotEmpty) 'lifeTags': cleanLifeTags,
      if (hasVec) 'embeddingInt8Base64': vec,
      if (isValidEmbedScale(scale)) 'scale': scale,
    };
  }

  Map<String, dynamic> toFirestoreMap() {
    final cleanEnLabel = sanitizeEnLabel(enLabel);
    final cleanLifeTags = lifeTags == null ? null : sanitizeLifeTags(lifeTags);
    final vec = embeddingInt8Base64;
    final cleanVec = (vec != null && vec.isNotEmpty && vec.length <= 2048)
        ? vec
        : null;
    final cleanScale = isValidEmbedScale(scale) ? scale : null;
    final cleanVersion =
        embeddingModelVersion != null && embeddingModelVersion!.trim().isNotEmpty
        ? embeddingModelVersion!.trim().substring(
            0,
            embeddingModelVersion!.trim().length.clamp(0, 120),
          )
        : null;

    return {
      'name': name,
      'category': category,
      'subcategory': subcategory,
      'colors': colors,
      'pattern': pattern,
      'fit': fit,
      'formality': formality,
      'weatherWeight': weatherWeight,
      'details': details,
      'styleTags': styleTags,
      'occasions': occasions,
      'imageUrl': imageUrl,
      'imagePublicId': imagePublicId,
      'localAssetPath': localAssetPath,
      'isFavorite': isFavorite,
      'isSample': isSample,
      'wearCount': wearCount,
      'lastWornAt': lastWornAt != null ? Timestamp.fromDate(lastWornAt!) : null,
      'price': price,
      'enLabel': ?cleanEnLabel,
      if (cleanLifeTags != null && cleanLifeTags.isNotEmpty)
        'lifeTags': cleanLifeTags,
      'embeddingInt8Base64': ?cleanVec,
      'scale': ?cleanScale,
      'embeddingModelVersion': ?cleanVersion,
      'createdAt': Timestamp.fromDate(createdAt),
      'updatedAt': Timestamp.fromDate(updatedAt),
    };
  }

  factory GarmentItem.fromMap(String id, Map<String, dynamic> map) {
    final now = DateTime.now();
    final rawVec = map['embeddingInt8Base64'];
    final cleanVec =
        rawVec is String && rawVec.isNotEmpty && rawVec.length <= 2048
        ? rawVec
        : null;
    final rawScale = map['scale'];
    final cleanScale = isValidEmbedScale(rawScale)
        ? (rawScale as num).toDouble()
        : null;
    final rawVersion = map['embeddingModelVersion'];
    final cleanVersion = rawVersion is String && rawVersion.trim().isNotEmpty
        ? rawVersion.trim().substring(0, rawVersion.trim().length.clamp(0, 120))
        : null;

    return GarmentItem(
      id: id,
      name: (map['name'] as String?)?.trim() ?? '',
      category: (map['category'] as String?)?.trim().toLowerCase() ?? 'unknown',
      subcategory: (map['subcategory'] as String?)?.trim(),
      colors: _readStringList(map['colors']),
      pattern: (map['pattern'] as String?)?.trim().toLowerCase(),
      fit: (map['fit'] as String?)?.trim().toLowerCase(),
      formality: (map['formality'] as String?)?.trim().toLowerCase(),
      weatherWeight: (map['weatherWeight'] as String?)?.trim().toLowerCase(),
      details: _readStringList(map['details']),
      styleTags: _readStringList(map['styleTags']),
      occasions: _readStringList(map['occasions']),
      imageUrl: map['imageUrl'] as String?,
      imagePublicId: map['imagePublicId'] as String?,
      localAssetPath: map['localAssetPath'] as String?,
      isFavorite: map['isFavorite'] as bool? ?? false,
      isSample: map['isSample'] as bool? ?? false,
      wearCount: (map['wearCount'] as num?)?.toInt() ?? 0,
      lastWornAt: _readDateTime(map['lastWornAt']),
      price: (map['price'] as num?)?.toInt(),
      enLabel: sanitizeEnLabel(map['enLabel']),
      lifeTags: map['lifeTags'] is List
          ? sanitizeLifeTags(map['lifeTags'])
          : null,
      embeddingInt8Base64: cleanVec,
      scale: cleanScale,
      embeddingModelVersion: cleanVersion,
      createdAt: _readDateTime(map['createdAt']) ?? now,
      updatedAt: _readDateTime(map['updatedAt']) ?? now,
    );
  }

  GarmentItem copyWith({
    String? id,
    String? name,
    String? category,
    String? subcategory,
    List<String>? colors,
    String? pattern,
    String? fit,
    String? formality,
    String? weatherWeight,
    List<String>? details,
    List<String>? styleTags,
    List<String>? occasions,
    String? imageUrl,
    String? imagePublicId,
    String? localAssetPath,
    bool? isFavorite,
    bool? isSample,
    int? wearCount,
    DateTime? lastWornAt,
    int? price,
    String? enLabel,
    List<String>? lifeTags,
    String? embeddingInt8Base64,
    double? scale,
    String? embeddingModelVersion,
    bool clearEmbedding = false,
    bool clearHiddenMetadata = false,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return GarmentItem(
      id: id ?? this.id,
      name: name ?? this.name,
      category: category ?? this.category,
      subcategory: subcategory ?? this.subcategory,
      colors: colors ?? this.colors,
      pattern: pattern ?? this.pattern,
      fit: fit ?? this.fit,
      formality: formality ?? this.formality,
      weatherWeight: weatherWeight ?? this.weatherWeight,
      details: details ?? this.details,
      styleTags: styleTags ?? this.styleTags,
      occasions: occasions ?? this.occasions,
      imageUrl: imageUrl ?? this.imageUrl,
      imagePublicId: imagePublicId ?? this.imagePublicId,
      localAssetPath: localAssetPath ?? this.localAssetPath,
      isFavorite: isFavorite ?? this.isFavorite,
      isSample: isSample ?? this.isSample,
      wearCount: wearCount ?? this.wearCount,
      lastWornAt: lastWornAt ?? this.lastWornAt,
      price: price ?? this.price,
      enLabel: clearHiddenMetadata ? null : (enLabel ?? this.enLabel),
      lifeTags: clearHiddenMetadata ? null : (lifeTags ?? this.lifeTags),
      embeddingInt8Base64: clearEmbedding
          ? null
          : (embeddingInt8Base64 ?? this.embeddingInt8Base64),
      scale: clearEmbedding ? null : (scale ?? this.scale),
      embeddingModelVersion: clearEmbedding
          ? null
          : (embeddingModelVersion ?? this.embeddingModelVersion),
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  static List<String> _readStringList(Object? raw) {
    if (raw is! List) return const [];
    return raw
        .whereType<String>()
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList(growable: false);
  }

  static DateTime? _readDateTime(Object? raw) {
    if (raw == null) return null;
    if (raw is Timestamp) return raw.toDate();
    if (raw is DateTime) return raw;
    if (raw is String) return DateTime.tryParse(raw);
    return null;
  }
}
