import 'package:cloud_firestore/cloud_firestore.dart';

import '../../domain/models/fashion_ai_models.dart';
import '../../domain/models/garment_item.dart';
import '../seed/sample_garments_seed.dart';

abstract class WardrobeRepository {
  Stream<List<GarmentItem>> watchGarments(String uid);
  Future<GarmentItem> createGarment(String uid, GarmentItem item);
  Future<void> updateGarment(
    String uid,
    GarmentItem item, {
    bool clearEmbedding = false,
    bool updateHiddenMetadata = false,
  });
  Future<void> updateGarmentEmbedding(
    String uid,
    String garmentId,
    GarmentEmbeddingPatch patch,
  );
  Future<void> seedSampleGarments(
    String uid, {
    SampleWardrobePack pack = SampleWardrobePack.women,
  });
  Future<void> clearSampleGarments(String uid);
  Future<void> setFavorite(String uid, String garmentId, bool isFavorite);
  Future<void> markWornToday(String uid, GarmentItem item);
  Future<void> deleteGarment(String uid, String garmentId);
}

class FirestoreWardrobeRepository implements WardrobeRepository {
  FirestoreWardrobeRepository({FirebaseFirestore? firestore})
    : _firestore = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _firestore;

  CollectionReference<Map<String, dynamic>> _garmentsCol(String uid) {
    return _firestore.collection('users').doc(uid).collection('garments');
  }

  @override
  Stream<List<GarmentItem>> watchGarments(String uid) {
    return _garmentsCol(uid)
        .orderBy('createdAt', descending: true)
        .snapshots()
        .map(
          (snapshot) => snapshot.docs
              .map((doc) => GarmentItem.fromMap(doc.id, doc.data()))
              .toList(growable: false),
        );
  }

  @override
  Future<GarmentItem> createGarment(String uid, GarmentItem item) async {
    final col = _garmentsCol(uid);
    final docRef = item.id.isEmpty ? col.doc() : col.doc(item.id);
    final now = DateTime.now();
    final saved = item.copyWith(id: docRef.id, createdAt: now, updatedAt: now);
    await docRef.set(saved.toFirestoreMap());
    return saved;
  }

  @override
  Future<void> updateGarment(
    String uid,
    GarmentItem item, {
    bool clearEmbedding = false,
    bool updateHiddenMetadata = false,
  }) async {
    final updated = item.copyWith(updatedAt: DateTime.now());
    final data = <String, dynamic>{
      'name': updated.name,
      'category': updated.category,
      'subcategory': updated.subcategory,
      'colors': updated.colors,
      'pattern': updated.pattern,
      'fit': updated.fit,
      'formality': updated.formality,
      'weatherWeight': updated.weatherWeight,
      'details': updated.details,
      'styleTags': updated.styleTags,
      'occasions': updated.occasions,
      'imageUrl': updated.imageUrl,
      'imagePublicId': updated.imagePublicId,
      'localAssetPath': updated.localAssetPath,
      'price': updated.price,
      'updatedAt': Timestamp.fromDate(updated.updatedAt),
    };

    if (clearEmbedding) {
      data['enLabel'] = null;
      data['lifeTags'] = null;
      data['embeddingInt8Base64'] = null;
      data['scale'] = null;
      data['embeddingModelVersion'] = null;
    } else if (updateHiddenMetadata && isEmbeddableCategory(updated.category)) {
      final cleanEnLabel = sanitizeEnLabel(updated.enLabel);
      final cleanLifeTags = sanitizeLifeTags(updated.lifeTags);
      data['enLabel'] = cleanEnLabel;
      data['lifeTags'] = cleanLifeTags.isNotEmpty ? cleanLifeTags : null;
      data['embeddingInt8Base64'] = null;
      data['scale'] = null;
      data['embeddingModelVersion'] = null;
    }

    await _garmentsCol(uid).doc(item.id).update(data);
  }

  @override
  Future<void> updateGarmentEmbedding(
    String uid,
    String garmentId,
    GarmentEmbeddingPatch patch,
  ) async {
    final cleanScale = isValidEmbedScale(patch.scale) ? patch.scale : null;
    final vec = patch.embeddingInt8Base64;
    final cleanVec = (vec != null && vec.isNotEmpty && vec.length <= 2048)
        ? vec
        : null;
    final rawVersion = patch.embeddingModelVersion?.trim();
    final cleanVersion = (rawVersion != null && rawVersion.isNotEmpty)
        ? rawVersion.substring(0, rawVersion.length.clamp(0, 120))
        : null;

    await _garmentsCol(uid).doc(garmentId).update({
      'enLabel': sanitizeEnLabel(patch.enLabel),
      'lifeTags': patch.lifeTags != null
          ? sanitizeLifeTags(patch.lifeTags)
          : null,
      'embeddingInt8Base64': cleanVec,
      'scale': cleanScale,
      'embeddingModelVersion': cleanVersion,
      'updatedAt': Timestamp.now(),
    });
  }

  @override
  Future<void> seedSampleGarments(
    String uid, {
    SampleWardrobePack pack = SampleWardrobePack.women,
  }) async {
    final col = _garmentsCol(uid);
    final existing = await col.where('isSample', isEqualTo: true).get();
    final samples = buildSampleGarments(pack: pack);
    final nextIds = samples.map((e) => e.id).toSet();

    final batch = _firestore.batch();
    for (final doc in existing.docs) {
      if (!nextIds.contains(doc.id)) {
        batch.delete(doc.reference);
      }
    }
    for (final item in samples) {
      batch.set(col.doc(item.id), item.toFirestoreMap());
    }
    await batch.commit();
  }

  @override
  Future<void> clearSampleGarments(String uid) async {
    final snapshot = await _garmentsCol(
      uid,
    ).where('isSample', isEqualTo: true).get();
    if (snapshot.docs.isEmpty) return;

    final batch = _firestore.batch();
    for (final doc in snapshot.docs) {
      batch.delete(doc.reference);
    }
    await batch.commit();
  }

  @override
  Future<void> setFavorite(
    String uid,
    String garmentId,
    bool isFavorite,
  ) async {
    await _garmentsCol(uid).doc(garmentId).update({
      'isFavorite': isFavorite,
      'updatedAt': Timestamp.now(),
    });
  }

  @override
  Future<void> markWornToday(String uid, GarmentItem item) async {
    final now = Timestamp.now();
    await _garmentsCol(uid).doc(item.id).update({
      'wearCount': FieldValue.increment(1),
      'lastWornAt': now,
      'updatedAt': now,
    });
  }

  @override
  Future<void> deleteGarment(String uid, String garmentId) async {
    await _garmentsCol(uid).doc(garmentId).delete();
  }
}
