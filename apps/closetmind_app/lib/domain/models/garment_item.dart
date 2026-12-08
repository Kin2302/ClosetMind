import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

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
  final DateTime createdAt;
  final DateTime updatedAt;

  /// Serializes strictly to the .NET 10 `OutfitItem` request contract.
  Map<String, dynamic> toBackendOutfitItemJson() {
    return {
      'itemId': id,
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
      'isFavorite': isFavorite,
      'wearCount': wearCount,
      if (lastWornAt != null) 'lastWornAt': lastWornAt!.toUtc().toIso8601String(),
    };
  }

  Map<String, dynamic> toFirestoreMap() {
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
      'createdAt': Timestamp.fromDate(createdAt),
      'updatedAt': Timestamp.fromDate(updatedAt),
    };
  }

  factory GarmentItem.fromMap(String id, Map<String, dynamic> map) {
    final now = DateTime.now();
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
