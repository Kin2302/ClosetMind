import 'dart:convert';

import 'package:closetmind_app/data/services/closet_api_client.dart';
import 'package:closetmind_app/data/services/garment_embed_service.dart';
import 'package:closetmind_app/domain/models/fashion_ai_models.dart';
import 'package:closetmind_app/domain/models/garment_item.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../helpers/fake_repositories.dart';

void main() {
  test('validates canonical 22 lifeTags, scale, understood, and missingItems', () {
    expect(canonicalLifeTags, hasLength(22));
    expect(
      sanitizeLifeTags(['WOMENSWEAR', 'unknown_tag', 'womenswear', 'rain_friendly']),
      ['womenswear', 'rain_friendly'],
    );
    expect(isEmbeddableCategory('top'), isTrue);
    expect(isEmbeddableCategory('dress'), isTrue);
    expect(isEmbeddableCategory('accessory'), isFalse);
    expect(isEmbeddableCategory('unknown'), isFalse);

    expect(isValidEmbedScale(0.0028), isTrue);
    expect(isValidEmbedScale(0), isFalse);
    expect(isValidEmbedScale(-1), isFalse);
    expect(isValidEmbedScale(1001), isFalse);

    expect(parseUnderstood(['  Đi làm ', 'đi làm', '', 'Trời nắng']), [
      'Đi làm',
      'Trời nắng',
    ]);
    final missing = parseMissingItems([
      {
        'targetCategory': 'outerwear',
        'reason': 'Thiếu áo khoác mỏng',
        'suggestedQueryEn': 'light cardigan',
      },
      {'targetCategory': '', 'reason': 'invalid'},
    ]);
    expect(missing, hasLength(1));
    expect(missing.single.targetCategory, 'outerwear');
    expect(missing.single.reason, 'Thiếu áo khoác mỏng');
  });

  test('shouldReembedGarment skips sample, accessory, and price-only edits', () {
    final now = DateTime(2026, 12, 14);
    final base = GarmentItem(
      id: 'g1',
      name: 'Áo sơ mi trắng',
      category: 'top',
      colors: const ['white'],
      embeddingInt8Base64: 'AQID',
      scale: 0.0028,
      createdAt: now,
      updatedAt: now,
    );

    expect(
      shouldReembedGarment(
        base,
        GarmentSemanticSnapshot.fromGarment(base),
        replaceImage: false,
      ),
      isFalse,
    );
    expect(
      shouldReembedGarment(
        base,
        GarmentSemanticSnapshot.fromGarment(base.copyWith(name: 'Áo sơ mi mới')),
        replaceImage: false,
      ),
      isTrue,
    );
    expect(
      shouldReembedGarment(
        base,
        GarmentSemanticSnapshot.fromGarment(base.copyWith(category: 'accessory')),
        replaceImage: true,
      ),
      isFalse,
    );
    expect(
      shouldReembedGarment(
        base.copyWith(isSample: true),
        GarmentSemanticSnapshot.fromGarment(base),
        replaceImage: true,
      ),
      isFalse,
    );
  });

  test('ApiGarmentEmbedService maps modelVersion and respects cancel guards', () async {
    var apiCalls = 0;
    late ApiGarmentEmbedService service;
    final client = ClosetApiClient(
      getIdToken: () async => 'jwt',
      initialOverrideUrl: 'https://example.com',
      httpClient: MockClient((req) async {
        apiCalls++;
        final body = jsonDecode(req.body) as Map<String, dynamic>;
        if (body['itemId'] == 'g2') {
          service.cancelPending('g2');
        }
        return http.Response(
          jsonEncode({
            'itemId': body['itemId'],
            'skipped': false,
            'enLabel': 'white cotton shirt',
            'lifeTags': ['womenswear', 'unisex'],
            'embeddingInt8Base64': 'AQID',
            'scale': 0.0028,
            'modelVersion': 'marqo-fashionsiglip-75-25-int8-v1',
          }),
          200,
        );
      }),
    );

    final now = DateTime(2026, 12, 14);
    final g1 = GarmentItem(
      id: 'g1',
      name: 'Áo sơ mi',
      category: 'top',
      createdAt: now,
      updatedAt: now,
    );
    final g2 = g1.copyWith(id: 'g2');
    final repo = InMemoryWardrobeRepository(initialItems: [g1, g2]);
    service = ApiGarmentEmbedService(
      apiClient: client,
      wardrobeRepository: repo,
    );

    // Skips sample & accessory without calling API.
    await service.embedInBackground(
      uid: 'u1',
      garmentId: 'g1',
      isSample: true,
      snapshot: GarmentSemanticSnapshot.fromGarment(g1),
      imageUrl: null,
      refreshMetadata: true,
    );
    expect(apiCalls, 0);

    // Normal embed updates Firestore fields.
    await service.embedInBackground(
      uid: 'u1',
      garmentId: 'g1',
      snapshot: GarmentSemanticSnapshot.fromGarment(g1),
      imageUrl: 'https://res.cloudinary.com/demo/image/upload/v1/shirt.jpg',
      refreshMetadata: false,
    );
    expect(apiCalls, 1);
    final updated = repo.snapshot.firstWhere((e) => e.id == 'g1');
    expect(updated.embeddingInt8Base64, 'AQID');
    expect(updated.scale, 0.0028);
    expect(updated.embeddingModelVersion, 'marqo-fashionsiglip-75-25-int8-v1');

    // Cancelled mid-flight does not overwrite.
    await service.embedInBackground(
      uid: 'u1',
      garmentId: 'g2',
      snapshot: GarmentSemanticSnapshot.fromGarment(g2),
      imageUrl: null,
      refreshMetadata: true,
    );
    final g2After = repo.snapshot.firstWhere((e) => e.id == 'g2');
    expect(g2After.embeddingInt8Base64, isNull);
  });
}
