import 'package:cloud_firestore/cloud_firestore.dart';

import '../../domain/models/planner_models.dart';

abstract class PlannerRepository {
  Future<StyleMemory> loadStyleMemory(String uid);
  Future<void> saveStyleMemory(String uid, StyleMemory memory);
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

  @override
  Future<StyleMemory> loadStyleMemory(String uid) async {
    final snapshot = await _memoryDoc(uid).get();
    return StyleMemory.fromMap(snapshot.data());
  }

  @override
  Future<void> saveStyleMemory(String uid, StyleMemory memory) =>
      _memoryDoc(uid).set({...memory.toMap(), 'updatedAt': Timestamp.now()});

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
}
