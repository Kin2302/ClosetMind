import 'package:flutter/foundation.dart';

import 'fashion_ai_models.dart';

/// Response contract for Backend `POST /api/garment-recognition`.
@immutable
class GarmentRecognitionResult {
  const GarmentRecognitionResult({
    required this.imageStatus,
    required this.name,
    required this.category,
    this.subcategory,
    this.colors = const [],
    this.pattern,
    this.fit,
    this.details = const [],
    this.styleTags = const [],
    this.formality,
    this.weatherWeight,
    this.enLabel,
    this.lifeTags = const [],
  });

  final String imageStatus;
  final String name;
  final String category;
  final String? subcategory;
  final List<String> colors;
  final String? pattern;
  final String? fit;
  final List<String> details;
  final List<String> styleTags;
  final String? formality;
  final String? weatherWeight;
  final String? enLabel;
  final List<String> lifeTags;

  bool get isSingle => imageStatus == 'single';

  /// User-facing guidance when AI cannot recognize a single garment cleanly.
  String? get nonSingleMessage => switch (imageStatus) {
    'single' => null,
    'multiple' =>
      'Ảnh có nhiều món đồ cùng lúc. Hãy chụp riêng từng món hoặc tự chỉnh thông tin bên dưới.',
    'none' =>
      'AI chưa nhận thấy trang phục hay phụ kiện rõ ràng trong ảnh. Bạn có thể chọn ảnh khác hoặc tự điền.',
    _ =>
      'Ảnh hơi mờ hoặc thiếu sáng nên AI chưa chắc chắn. Bạn có thể chụp lại rõ hơn hoặc tự nhập thông tin.',
  };

  factory GarmentRecognitionResult.fromJson(Map<String, dynamic> json) {
    final status =
        (json['imageStatus'] as String?)?.trim().toLowerCase() ?? 'unclear';
    final isSingle = status == 'single';
    return GarmentRecognitionResult(
      imageStatus: status,
      name: (json['name'] as String?)?.trim() ?? '',
      category:
          (json['category'] as String?)?.trim().toLowerCase() ?? 'unknown',
      subcategory: _readOptional(json['subcategory']),
      colors: _readStringList(json['colors'], lowercase: true),
      pattern: _readOptional(json['pattern'], lowercase: true),
      fit: _readOptional(json['fit'], lowercase: true),
      details: _readStringList(json['details']),
      styleTags: _readStringList(json['styleTags']),
      formality: _readOptional(json['formality'], lowercase: true),
      weatherWeight: _readOptional(json['weatherWeight'], lowercase: true),
      enLabel: isSingle ? sanitizeEnLabel(json['enLabel']) : null,
      lifeTags: isSingle ? sanitizeLifeTags(json['lifeTags']) : const [],
    );
  }

  static String? _readOptional(Object? raw, {bool lowercase = false}) {
    if (raw is! String) return null;
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    return lowercase ? trimmed.toLowerCase() : trimmed;
  }

  static List<String> _readStringList(Object? raw, {bool lowercase = false}) {
    if (raw is! List) return const [];
    final out = <String>[];
    for (final entry in raw) {
      if (entry is! String) continue;
      final value = lowercase ? entry.trim().toLowerCase() : entry.trim();
      if (value.isNotEmpty && !out.contains(value)) {
        out.add(value);
      }
    }
    return List<String>.unmodifiable(out);
  }
}
