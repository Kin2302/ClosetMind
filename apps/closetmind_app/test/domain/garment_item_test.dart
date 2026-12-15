import 'dart:io';

import 'package:closetmind_app/data/seed/sample_garments_seed.dart';
import 'package:closetmind_app/domain/models/fashion_ai_models.dart';
import 'package:closetmind_app/domain/models/garment_item.dart';
import 'package:closetmind_app/domain/models/wardrobe_catalog.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('GarmentItem contract', () {
    test('toBackendOutfitItemJson matches .NET 10 OutfitItem schema', () {
      final now = DateTime(2026, 11, 23);
      final item = GarmentItem(
        id: 'item-1',
        name: 'Áo sơ mi màu be',
        category: 'top',
        subcategory: 'Áo sơ mi',
        colors: const ['beige'],
        pattern: 'solid',
        fit: 'relaxed',
        formality: 'smart_casual',
        weatherWeight: 'light',
        details: const ['Cổ bẻ'],
        styleTags: const ['tối giản'],
        occasions: const ['work', 'casual'],
        isFavorite: true,
        wearCount: 4,
        lastWornAt: DateTime.utc(2026, 11, 20, 8),
        price: 650000,
        createdAt: now,
        updatedAt: now,
      );

      final json = item.toBackendOutfitItemJson();

      expect(json['itemId'], 'item-1');
      expect(json['name'], 'Áo sơ mi màu be');
      expect(json['category'], 'top');
      expect(json['formality'], 'smart_casual');
      expect(json['weatherWeight'], 'light');
      expect(json['colors'], ['beige']);
      expect(json['occasions'], ['work', 'casual']);
      expect(json['isFavorite'], isTrue);
      expect(json['wearCount'], 4);
      expect(json['lastWornAt'], '2026-11-20T08:00:00.000Z');
      // Firestore-only fields must not leak into the .NET 10 OutfitItem payload.
      expect(json.containsKey('price'), isFalse);
      expect(json.containsKey('isSample'), isFalse);
    });

    test('fromMap parses ISO strings and optional nulls backward-compatibly', () {
      final parsed = GarmentItem.fromMap('legacy-1', {
        'name': 'Quần jeans xanh',
        'category': 'pants',
        'colors': ['blue'],
        'details': <String>[],
        'styleTags': <String>[],
        'occasions': ['casual'],
        'createdAt': '2026-11-01T10:00:00Z',
        'updatedAt': '2026-11-02T10:00:00Z',
      });

      expect(parsed.id, 'legacy-1');
      expect(parsed.formality, isNull);
      expect(parsed.weatherWeight, isNull);
      expect(parsed.price, isNull);
      expect(parsed.wearCount, 0);
      expect(parsed.isFavorite, isFalse);
    });

    test('sample wardrobe seed has women (20), men (18), and both (29) packs with valid assets', () {
      final women = buildSampleGarments(pack: SampleWardrobePack.women);
      final men = buildSampleGarments(pack: SampleWardrobePack.men);
      final both = buildSampleGarments(pack: SampleWardrobePack.both);

      expect(women.length, 20);
      expect(men.length, 18);
      expect(both.length, 29);

      expect(women.every((e) => e.isSample), isTrue);
      expect(men.every((e) => e.isSample), isTrue);
      expect(both.every((e) => e.isSample), isTrue);
      expect(both.every((e) => e.localAssetPath != null), isTrue);
      expect(both.map((e) => e.id).toSet().length, 29);

      for (final item in both) {
        expect(File(item.localAssetPath!).existsSync(), isTrue,
            reason: 'Missing asset ${item.localAssetPath}');
      }

      for (final item in [...women, ...men, ...both]) {
        expect(item.enLabel, isNotNull);
        expect(item.enLabel!.isNotEmpty, isTrue);
        expect(item.lifeTags, isNotNull);
        expect(item.lifeTags!.isNotEmpty, isTrue);
        for (final tag in item.lifeTags!) {
          expect(canonicalLifeTags, contains(tag));
        }
        final map = item.toFirestoreMap();
        expect(map['enLabel'], item.enLabel);
        expect(map['lifeTags'], item.lifeTags);
        if (isEmbeddableCategory(item.category)) {
          expect(item.embeddingInt8Base64, isNotNull);
          expect(item.embeddingInt8Base64!.length, inInclusiveRange(1, 2048));
          expect(item.scale, isNotNull);
          expect(item.scale!, greaterThan(0));
          expect(item.embeddingModelVersion, isNotNull);
          expect(map['embeddingInt8Base64'], item.embeddingInt8Base64);
          expect(map['scale'], item.scale);
          expect(map['embeddingModelVersion'], item.embeddingModelVersion);
        } else {
          expect(item.embeddingInt8Base64, isNull);
          expect(item.scale, isNull);
          expect(map.containsKey('embeddingInt8Base64'), isFalse);
          expect(map.containsKey('scale'), isFalse);
        }
      }

      expect(detectLoadedSamplePack(women), SampleWardrobePack.women);
      expect(detectLoadedSamplePack(men), SampleWardrobePack.men);
      expect(detectLoadedSamplePack(both), SampleWardrobePack.both);
      expect(detectLoadedSamplePack(const []), isNull);

      expect(women.any((e) => e.category == 'top'), isTrue);
      expect(women.any((e) => e.category == 'pants'), isTrue);
      expect(women.any((e) => e.category == 'skirt'), isTrue);
      expect(women.any((e) => e.category == 'dress'), isTrue);
      expect(women.any((e) => e.category == 'outerwear'), isTrue);
      expect(women.any((e) => e.category == 'shoes'), isTrue);
      expect(women.any((e) => e.category == 'accessory'), isTrue);
    });

    test('WardrobeCatalog formats VND and relative last worn dates', () {
      final ref = DateTime(2026, 11, 23, 12);
      expect(WardrobeCatalog.formatVnd(650000), '650.000 ₫');
      expect(WardrobeCatalog.formatLastWorn(null, now: ref), 'Chưa mặc lần nào');
      expect(WardrobeCatalog.formatLastWorn(ref, now: ref), 'Mặc hôm nay');
      expect(
        WardrobeCatalog.formatLastWorn(
          ref.subtract(const Duration(days: 1)),
          now: ref,
        ),
        'Mặc hôm qua',
      );
      expect(
        WardrobeCatalog.formatLastWorn(
          ref.subtract(const Duration(days: 5)),
          now: ref,
        ),
        'Mặc 5 ngày trước',
      );
    });

    test('GarmentItem round-trips 5 hidden AI fields, caps arrays, and clears embedding', () {
      final now = DateTime(2026, 12, 14);
      final item = GarmentItem.fromMap('g-ai', {
        'name': 'Áo sơ mi',
        'category': 'top',
        'colors': ['white', 'black', 'beige', 'blue', 'gray', 'red'],
        'details': ['1', '2', '3', '4', '5', '6', '7'],
        'styleTags': ['a', 'b', 'c', 'd', 'e', 'f'],
        'occasions': ['work', 'casual', 'date', 'study', 'active', 'cultural', 'formal_event', 'extra'],
        'enLabel': 'white cotton shirt',
        'lifeTags': ['womenswear', 'invalid_tag'],
        'embeddingInt8Base64': 'AQID',
        'scale': 0.0028,
        'embeddingModelVersion': 'marqo-v1',
        'createdAt': now.toIso8601String(),
        'updatedAt': now.toIso8601String(),
      });

      expect(item.enLabel, 'white cotton shirt');
      expect(item.lifeTags, ['womenswear']);
      expect(item.embeddingInt8Base64, 'AQID');
      expect(item.scale, 0.0028);
      expect(item.embeddingModelVersion, 'marqo-v1');

      final backend = item.toBackendOutfitItemJson();
      expect((backend['colors'] as List), hasLength(5));
      expect((backend['details'] as List), hasLength(6));
      expect((backend['styleTags'] as List), hasLength(5));
      expect((backend['occasions'] as List), hasLength(7));
      expect(backend['enLabel'], 'white cotton shirt');
      expect(backend['lifeTags'], ['womenswear']);
      expect(backend['embeddingInt8Base64'], 'AQID');
      expect(backend['scale'], 0.0028);
      expect(backend.containsKey('embeddingModelVersion'), isFalse);

      final cleared = item.copyWith(clearEmbedding: true, clearHiddenMetadata: true);
      expect(cleared.enLabel, isNull);
      expect(cleared.lifeTags, isNull);
      expect(cleared.embeddingInt8Base64, isNull);
      expect(cleared.scale, isNull);
      expect(cleared.embeddingModelVersion, isNull);
    });
  });
}
