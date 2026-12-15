import '../../domain/models/fashion_ai_models.dart';
import '../repositories/wardrobe_repository.dart';
import 'closet_api_client.dart';

abstract class GarmentEmbedService {
  Future<void> embedInBackground({
    required String uid,
    required String garmentId,
    required GarmentSemanticSnapshot snapshot,
    required String? imageUrl,
    bool isSample = false,
    String? enLabel,
    List<String>? lifeTags,
    required bool refreshMetadata,
  });

  void cancelPending(String garmentId);

  void cancelAll();
}

class ApiGarmentEmbedService implements GarmentEmbedService {
  ApiGarmentEmbedService({
    required this._apiClient,
    required this._wardrobeRepository,
  });

  final ClosetApiClient _apiClient;
  final WardrobeRepository _wardrobeRepository;

  final Map<String, int> _generationById = <String, int>{};
  int _globalEpoch = 0;

  static final RegExp _cloudinaryHttpsRe = RegExp(
    r'^https://res\.cloudinary\.com/[^/\s]+/.{1,950}$',
    caseSensitive: false,
  );

  @override
  void cancelPending(String garmentId) {
    _generationById[garmentId] = (_generationById[garmentId] ?? 0) + 1;
  }

  @override
  void cancelAll() {
    _globalEpoch++;
    _generationById.clear();
  }

  @override
  Future<void> embedInBackground({
    required String uid,
    required String garmentId,
    required GarmentSemanticSnapshot snapshot,
    required String? imageUrl,
    bool isSample = false,
    String? enLabel,
    List<String>? lifeTags,
    required bool refreshMetadata,
  }) async {
    if (uid.isEmpty ||
        garmentId.isEmpty ||
        isSample ||
        !isEmbeddableCategory(snapshot.category)) {
      return;
    }

    final epoch = _globalEpoch;
    final token = (_generationById[garmentId] ?? 0) + 1;
    _generationById[garmentId] = token;

    final safeImageUrl =
        imageUrl != null && _cloudinaryHttpsRe.hasMatch(imageUrl.trim())
        ? imageUrl.trim()
        : null;

    final cleanName = snapshot.name.trim();
    final cappedName = cleanName.length <= 120
        ? cleanName
        : cleanName.substring(0, 120);
    final rawSub = snapshot.subcategory?.trim();
    final cappedSub = (rawSub != null && rawSub.isNotEmpty)
        ? (rawSub.length <= 60 ? rawSub : rawSub.substring(0, 60))
        : null;

    final cleanEnLabel = sanitizeEnLabel(enLabel);
    final cleanLifeTags = sanitizeLifeTags(lifeTags);

    try {
      final res = await _apiClient.postJson(
        '/api/garments/embed',
        {
          'itemId': garmentId,
          'name': cappedName,
          'category': snapshot.category.trim().toLowerCase(),
          'subcategory': cappedSub,
          'colors': snapshot.colors.take(5).toList(growable: false),
          'pattern': snapshot.pattern,
          'fit': snapshot.fit,
          'formality': snapshot.formality,
          'weatherWeight': snapshot.weatherWeight,
          'details': snapshot.details.take(6).toList(growable: false),
          'styleTags': snapshot.styleTags.take(5).toList(growable: false),
          'imageUrl': safeImageUrl,
          'enLabel': cleanEnLabel,
          'lifeTags': cleanLifeTags.isNotEmpty ? cleanLifeTags : null,
          'refreshMetadata': refreshMetadata,
        },
        timeout: const Duration(seconds: 65),
      );

      if (epoch != _globalEpoch || _generationById[garmentId] != token) {
        return;
      }

      if (res['skipped'] == true) {
        return;
      }

      final rawVec = res['embeddingInt8Base64'];
      final rawScale = res['scale'];
      if (rawVec is! String || rawVec.isEmpty || !isValidEmbedScale(rawScale)) {
        return;
      }

      final rawVersion = res['modelVersion'];
      final modelVersion = rawVersion is String && rawVersion.trim().isNotEmpty
          ? rawVersion.trim().substring(
              0,
              rawVersion.trim().length.clamp(0, 120),
            )
          : null;

      final resEnLabel = sanitizeEnLabel(res['enLabel']) ?? cleanEnLabel;
      final resLifeTags = res['lifeTags'] is List
          ? sanitizeLifeTags(res['lifeTags'])
          : (cleanLifeTags.isNotEmpty ? cleanLifeTags : null);

      await _wardrobeRepository.updateGarmentEmbedding(
        uid,
        garmentId,
        GarmentEmbeddingPatch(
          enLabel: resEnLabel,
          lifeTags: resLifeTags,
          embeddingInt8Base64: rawVec.length <= 2048
              ? rawVec
              : rawVec.substring(0, 2048),
          scale: (rawScale as num).toDouble(),
          embeddingModelVersion: modelVersion,
        ),
      );
    } catch (_) {
      // Background embedding must never disrupt the user's save flow.
    }
  }
}
