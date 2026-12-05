import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';

import '../../domain/models/garment_item.dart';
import 'closet_api_client.dart';

@immutable
class TryOnModelPreset {
  const TryOnModelPreset({
    required this.id,
    required this.label,
    required this.assetPath,
  });

  final String id;
  final String label;
  final String assetPath;
}

const List<TryOnModelPreset> kStandardTryOnModels = [
  TryOnModelPreset(
    id: 'female',
    label: 'Người mẫu nữ',
    assetPath: 'assets/tryon_models/model_female.jpg',
  ),
  TryOnModelPreset(
    id: 'male',
    label: 'Người mẫu nam',
    assetPath: 'assets/tryon_models/model_male.jpg',
  ),
];

@immutable
class LoadedImageBytes {
  const LoadedImageBytes({
    required this.bytes,
    required this.filename,
    required this.contentType,
  });

  final Uint8List bytes;
  final String filename;
  final MediaType contentType;
}

@immutable
class TryOnRunResult {
  const TryOnRunResult({
    required this.imageBytes,
    required this.contentType,
    required this.fromCache,
    this.stages,
    this.partialNotice,
  });

  final Uint8List imageBytes;
  final String contentType;
  final bool fromCache;
  final String? stages;
  final String? partialNotice;
}

@immutable
class OutfitTryOnItem {
  const OutfitTryOnItem({
    required this.image,
    required this.category,
    this.garmentPhotoType = 'flat-lay',
  });

  final LoadedImageBytes image;
  final String category;
  final String garmentPhotoType;
}

abstract class TryOnImageLoader {
  Future<LoadedImageBytes> loadAsset(String assetPath);
  Future<LoadedImageBytes> loadGarment(GarmentItem item);
}

class DefaultTryOnImageLoader implements TryOnImageLoader {
  DefaultTryOnImageLoader({http.Client? httpClient})
    : _http = httpClient ?? http.Client();

  final http.Client _http;

  @override
  Future<LoadedImageBytes> loadAsset(String assetPath) async {
    final data = await rootBundle.load(assetPath);
    final bytes = data.buffer.asUint8List();
    if (bytes.isEmpty) {
      throw const ClosetApiException('Không thể đọc ảnh mẫu từ ứng dụng.');
    }
    if (bytes.length > TryOnService.maxImageBytes) {
      throw const ClosetApiException('Ảnh mẫu vượt giới hạn 8 MB.');
    }
    final type = TryOnService.detectImageMediaType(bytes);
    if (type == null) {
      throw const ClosetApiException('Ảnh mẫu cần là JPEG, PNG hoặc WebP.');
    }
    final filename = assetPath.split('/').last;
    return LoadedImageBytes(bytes: bytes, filename: filename, contentType: type);
  }

  @override
  Future<LoadedImageBytes> loadGarment(GarmentItem item) async {
    final url = item.imageUrl?.trim();
    if (url != null && url.isNotEmpty) {
      try {
        final response = await _http
            .get(Uri.parse(url))
            .timeout(const Duration(seconds: 20));
        if (response.statusCode < 200 || response.statusCode >= 300) {
          throw const ClosetApiException(
            'Không thể tải ảnh món đồ để thử đồ. Vui lòng thử lại.',
          );
        }
        final bytes = response.bodyBytes;
        if (bytes.isEmpty) {
          throw const ClosetApiException('Ảnh món đồ đang trống.');
        }
        if (bytes.length > TryOnService.maxImageBytes) {
          throw const ClosetApiException('Ảnh món đồ vượt giới hạn 8 MB.');
        }
        final type = TryOnService.detectImageMediaType(bytes);
        if (type == null) {
          throw const ClosetApiException('Ảnh món đồ cần là JPEG, PNG hoặc WebP.');
        }
        final ext = type.subtype == 'png'
            ? '.png'
            : type.subtype == 'webp'
            ? '.webp'
            : '.jpg';
        return LoadedImageBytes(
          bytes: bytes,
          filename: 'garment$ext',
          contentType: type,
        );
      } on TimeoutException {
        throw const ClosetApiException(
          'Tải ảnh món đồ quá chậm. Vui lòng kiểm tra mạng và thử lại.',
        );
      } on SocketException {
        throw const ClosetApiException(
          'Không có kết nối mạng để tải ảnh món đồ.',
        );
      }
    }

    final asset = item.localAssetPath?.trim();
    if (asset != null && asset.isNotEmpty) {
      return loadAsset(asset);
    }

    throw const ClosetApiException('Món đồ này chưa có ảnh để thử đồ.');
  }
}

abstract class TryOnService {
  static const int maxImageBytes = 8 * 1024 * 1024;

  /// Maps Firestore/Backend Garment category to FASHN VTON 1.5 category.
  /// Returns null for unsupported categories (e.g. shoes, accessory).
  static String? mapGarmentCategory(String category) {
    switch (category.trim().toLowerCase()) {
      case 'top':
      case 'outerwear':
        return 'tops';
      case 'pants':
      case 'skirt':
        return 'bottoms';
      case 'dress':
        return 'one-pieces';
      default:
        return null;
    }
  }

  static bool isGarmentSupported(GarmentItem item) =>
      mapGarmentCategory(item.category) != null;

  /// Maps Firestore/Backend Garment category to Multi-Item Outfit Try-On category.
  static String? mapOutfitCategory(String category) {
    switch (category.trim().toLowerCase()) {
      case 'top':
        return 'tops';
      case 'outerwear':
        return 'outerwear';
      case 'pants':
      case 'skirt':
        return 'bottoms';
      case 'dress':
        return 'one-pieces';
      case 'shoes':
        return 'shoes';
      case 'accessory':
        return 'accessory';
      default:
        return null;
    }
  }

  static bool isOutfitGarmentSupported(GarmentItem item) =>
      mapOutfitCategory(item.category) != null;

  /// Pure anatomical slot selection shared between FittingRoom (max 6) and TryOn (max 4).
  static List<T> applyOutfitSlotSelection<T>(
    List<T> current,
    T item, {
    required String Function(T) idOf,
    required String Function(T) categoryOf,
    required int maxItems,
  }) {
    final targetId = idOf(item);
    final existingIdx = current.indexWhere((e) => idOf(e) == targetId);
    if (existingIdx != -1) {
      return [
        for (var i = 0; i < current.length; i++)
          if (i != existingIdx) current[i],
      ];
    }

    final cat = categoryOf(item).trim().toLowerCase();
    final next = <T>[];
    for (final e in current) {
      final existingCat = categoryOf(e).trim().toLowerCase();
      final conflict = switch (cat) {
        'top' => existingCat == 'top' || existingCat == 'dress',
        'pants' || 'skirt' =>
          existingCat == 'pants' ||
              existingCat == 'skirt' ||
              existingCat == 'dress',
        'dress' =>
          existingCat == 'dress' ||
              existingCat == 'top' ||
              existingCat == 'pants' ||
              existingCat == 'skirt',
        'outerwear' => existingCat == 'outerwear',
        'shoes' => existingCat == 'shoes',
        _ => false,
      };
      if (conflict) continue;
      if (cat == 'accessory' && existingCat == 'accessory') {
        continue;
      }
      next.add(e);
    }

    if (cat == 'accessory') {
      // Keep at most 1 previous accessory (the most recent) when adding a 2nd.
      final existingAccessories = current
          .where((e) => categoryOf(e).trim().toLowerCase() == 'accessory')
          .toList(growable: false);
      if (existingAccessories.isNotEmpty) {
        next.add(existingAccessories.last);
      }
    }

    next.add(item);
    if (next.length > maxItems) {
      return next.sublist(next.length - maxItems);
    }
    return next;
  }

  static MediaType? detectImageMediaType(Uint8List bytes) {
    if (bytes.length >= 8 &&
        bytes[0] == 137 &&
        bytes[1] == 80 &&
        bytes[2] == 78 &&
        bytes[3] == 71 &&
        bytes[4] == 13 &&
        bytes[5] == 10 &&
        bytes[6] == 26 &&
        bytes[7] == 10) {
      return MediaType('image', 'png');
    }
    if (bytes.length >= 3 && bytes[0] == 255 && bytes[1] == 216 && bytes[2] == 255) {
      return MediaType('image', 'jpeg');
    }
    if (bytes.length >= 12 &&
        bytes[0] == 0x52 && // R
        bytes[1] == 0x49 && // I
        bytes[2] == 0x46 && // F
        bytes[3] == 0x46 && // F
        bytes[8] == 0x57 && // W
        bytes[9] == 0x45 && // E
        bytes[10] == 0x42 && // B
        bytes[11] == 0x50) {
      return MediaType('image', 'webp');
    }
    return null;
  }

  Future<TryOnRunResult> tryOn({
    required LoadedImageBytes personImage,
    required LoadedImageBytes garmentImage,
    required String category,
    String garmentPhotoType = 'flat-lay',
  });

  Future<TryOnRunResult> tryOnOutfit({
    required LoadedImageBytes personImage,
    required List<OutfitTryOnItem> items,
  });
}

class ApiTryOnService implements TryOnService {
  ApiTryOnService({required this._apiClient});

  final ClosetApiClient _apiClient;

  @override
  Future<TryOnRunResult> tryOn({
    required LoadedImageBytes personImage,
    required LoadedImageBytes garmentImage,
    required String category,
    String garmentPhotoType = 'flat-lay',
  }) async {
    final response = await _apiClient.postMultipartBinary(
      '/api/try-on',
      fields: {
        'Category': category,
        'GarmentPhotoType': garmentPhotoType,
        'ConsentConfirmed': 'true',
      },
      files: [
        http.MultipartFile.fromBytes(
          'PersonImage',
          personImage.bytes,
          filename: personImage.filename,
          contentType: personImage.contentType,
        ),
        http.MultipartFile.fromBytes(
          'GarmentImage',
          garmentImage.bytes,
          filename: garmentImage.filename,
          contentType: garmentImage.contentType,
        ),
      ],
    );

    final cacheHeader = (response.headers['x-tryon-cache'] ?? '').toUpperCase();
    return TryOnRunResult(
      imageBytes: response.bytes,
      contentType: response.contentType,
      fromCache: cacheHeader == 'HIT',
    );
  }

  @override
  Future<TryOnRunResult> tryOnOutfit({
    required LoadedImageBytes personImage,
    required List<OutfitTryOnItem> items,
  }) async {
    final fields = <String, String>{'ConsentConfirmed': 'true'};
    final files = <http.MultipartFile>[
      http.MultipartFile.fromBytes(
        'PersonImage',
        personImage.bytes,
        filename: personImage.filename,
        contentType: personImage.contentType,
      ),
    ];

    for (var i = 0; i < items.length; i++) {
      final item = items[i];
      fields['Categories[$i]'] = item.category;
      fields['GarmentPhotoTypes[$i]'] = item.garmentPhotoType;
      files.add(
        http.MultipartFile.fromBytes(
          'GarmentImages',
          item.image.bytes,
          filename: item.image.filename,
          contentType: item.image.contentType,
        ),
      );
    }

    final response = await _apiClient.postMultipartBinary(
      '/api/try-on/outfit',
      fields: fields,
      files: files,
      timeout: const Duration(seconds: 240),
    );

    final cacheHeader = (response.headers['x-tryon-cache'] ?? '').toUpperCase();
    final stagesHeader = response.headers['x-tryon-stages'];
    final partialHeader = (response.headers['x-tryon-partial'] ?? '').toLowerCase();
    final partialNotice = partialHeader == 'accessories-skipped'
        ? 'Đã mặc thử quần áo; giày/phụ kiện tạm bỏ qua do dịch vụ phụ kiện đang bận hoặc chưa cấu hình.'
        : null;

    return TryOnRunResult(
      imageBytes: response.bytes,
      contentType: response.contentType,
      fromCache: cacheHeader == 'HIT' || cacheHeader == 'PARTIAL',
      stages: stagesHeader,
      partialNotice: partialNotice,
    );
  }
}
