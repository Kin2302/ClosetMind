import 'package:cloud_firestore/cloud_firestore.dart';

import '../../domain/models/planner_models.dart';
import '../../domain/models/travel_packing_models.dart';

abstract class PlannerRepository {
  Stream<StyleMemory> watchStyleMemory(String uid);
  Future<StyleMemory> loadStyleMemory(String uid);
  Future<void> saveStyleMemory(String uid, StyleMemory memory);
  Stream<WeeklyPlan?> watchPlan(String uid);
  Future<WeeklyPlan?> loadPlan(String uid);
  Future<void> savePlan(String uid, WeeklyPlan plan);

  /// Ghi nhận "đã mặc" nguyên tử: wearCount/lastWornAt của các món, Style Memory
  /// và (nếu có) ngày tương ứng trong lịch tuần.
  Future<void> commitWorn(
    String uid, {
    required List<String> garmentIds,
    required StyleMemory memory,
    WeeklyPlan? plan,
  });

  Stream<TravelPackingPlan?> watchPackingPlan(String uid);
  Future<void> savePackingPlan(String uid, TravelPackingPlan plan);
  Future<void> updatePackingCheckedItems(
    String uid,
    List<String> checkedItemIds,
  );
  Future<void> deletePackingPlan(String uid);
}

class FirestorePlannerRepository implements PlannerRepository {
  FirestorePlannerRepository({FirebaseFirestore? firestore}) : _injected = firestore;

  final FirebaseFirestore? _injected;

  // Truy cập muộn để test không cần khởi tạo Firebase khi chưa dùng tới.
  FirebaseFirestore get _firestore => _injected ?? FirebaseFirestore.instance;

  DocumentReference<Map<String, dynamic>> _memoryDoc(String uid) => _firestore
      .collection('users')
      .doc(uid)
      .collection('preferences')
      .doc('styleMemory');

  DocumentReference<Map<String, dynamic>> _planDoc(String uid) => _firestore
      .collection('users')
      .doc(uid)
      .collection('weeklyPlans')
      .doc('current');

  DocumentReference<Map<String, dynamic>> _packingDoc(String uid) => _firestore
      .collection('users')
      .doc(uid)
      .collection('packingPlans')
      .doc('current');

  @override
  Stream<StyleMemory> watchStyleMemory(String uid) => _memoryDoc(uid)
      .snapshots()
      .map((snapshot) => StyleMemory.fromMap(snapshot.data()));

  @override
  Future<StyleMemory> loadStyleMemory(String uid) async {
    final snapshot = await _memoryDoc(uid).get();
    return StyleMemory.fromMap(snapshot.data());
  }

  @override
  Future<void> saveStyleMemory(String uid, StyleMemory memory) =>
      _memoryDoc(uid).set({...memory.toMap(), 'updatedAt': Timestamp.now()});

  @override
  Stream<WeeklyPlan?> watchPlan(String uid) => _planDoc(uid)
      .snapshots()
      .map((snapshot) => snapshot.exists ? WeeklyPlan.tryParse(snapshot.data()) : null);

  @override
  Future<WeeklyPlan?> loadPlan(String uid) async {
    final snapshot = await _planDoc(uid).get();
    return WeeklyPlan.tryParse(snapshot.data());
  }

  @override
  Future<void> savePlan(String uid, WeeklyPlan plan) =>
      _planDoc(uid).set({...plan.toMap(), 'updatedAt': Timestamp.now()});

  @override
  Future<void> commitWorn(
    String uid, {
    required List<String> garmentIds,
    required StyleMemory memory,
    WeeklyPlan? plan,
  }) async {
    final now = Timestamp.now();
    final batch = _firestore.batch();
    final garments = _firestore.collection('users').doc(uid).collection('garments');
    for (final id in garmentIds) {
      batch.update(garments.doc(id), {
        'wearCount': FieldValue.increment(1),
        'lastWornAt': now,
        'updatedAt': now,
      });
    }
    batch.set(_memoryDoc(uid), {...memory.toMap(), 'updatedAt': now});
    if (plan != null) {
      batch.set(_planDoc(uid), {...plan.toMap(), 'updatedAt': now});
    }
    await batch.commit();
  }

  @override
  Stream<TravelPackingPlan?> watchPackingPlan(String uid) async* {
    yield* _packingDoc(uid).snapshots().map((snap) {
      if (!snap.exists) return null;
      return TravelPackingPlan.tryParseFirestore(snap.data());
    });
  }

  @override
  Future<void> savePackingPlan(String uid, TravelPackingPlan plan) =>
      _packingDoc(uid).set(plan.toFirestoreMap());

  @override
  Future<void> updatePackingCheckedItems(
    String uid,
    List<String> checkedItemIds,
  ) {
    final unique = <String>[];
    final seen = <String>{};
    for (final raw in checkedItemIds) {
      final trimmed = raw.trim();
      if (trimmed.isEmpty || !seen.add(trimmed)) continue;
      unique.add(trimmed);
      if (unique.length >= kMaxPackingItems) break;
    }
    return _packingDoc(uid).update({
      'checkedItemIds': unique,
      'updatedAt': Timestamp.now(),
    });
  }

  @override
  Future<void> deletePackingPlan(String uid) => _packingDoc(uid).delete();
}
