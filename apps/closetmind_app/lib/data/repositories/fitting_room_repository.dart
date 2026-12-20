import 'package:cloud_firestore/cloud_firestore.dart';

import '../../domain/models/fitting_room_models.dart';
import 'auth_repository.dart';

class FittingRoomException implements Exception {
  const FittingRoomException(this.message);

  final String message;

  @override
  String toString() => message;
}

abstract class FittingRoomRepository {
  Stream<List<FittingRoom>> watchHostedOpenRooms(String uid);
  Future<List<FittingRoom>> loadHostedOpenRooms(String uid);

  Future<FittingRoom> createRoom({
    required AppUser host,
    required String title,
    required bool allowGuestContribute,
  });

  Future<FittingRoom> createRoomWithOutfits({
    required AppUser host,
    required String title,
    required List<PreloadedRoomOutfit> outfits,
    bool allowGuestContribute = true,
  });

  Future<FittingRoom> joinRoom({
    required String roomCode,
    required AppUser user,
  });

  Future<void> leaveRoom({required String roomCode, required String uid});

  Stream<FittingRoom?> watchRoom(String roomCode);
  Stream<List<RoomMember>> watchMembers(String roomCode);
  Stream<List<RoomGarmentSnapshot>> watchRackItems(String roomCode);
  Stream<List<RoomOutfitLook>> watchLooks(String roomCode);
  Stream<List<RoomVote>> watchVotes(String roomCode);
  Stream<List<RoomComment>> watchComments(String roomCode);

  Future<RoomOutfitLook> createLook({
    required String roomCode,
    required String lookId,
    required String title,
    required String authorUid,
    required String authorName,
    double? frameX,
    double? frameY,
  });

  Future<void> updateLookPosition({
    required String roomCode,
    required String lookId,
    required double frameX,
    required double frameY,
  });

  Future<void> transferItemBetweenLookAndScratchpad({
    required String roomCode,
    String? sourceLookId,
    List<RoomGarmentSnapshot>? nextSourceLookItems,
    String? targetLookId,
    List<RoomGarmentSnapshot>? nextTargetLookItems,
    List<RoomGarmentSnapshot>? nextBoardItems,
    RoomGarmentSnapshot? rackItemToSave,
  });

  Future<void> putItemOnLook({
    required String roomCode,
    required String lookId,
    required RoomGarmentSnapshot item,
    required List<RoomGarmentSnapshot> nextItems,
    required bool saveToRack,
  });

  Future<void> updateLookItems({
    required String roomCode,
    required String lookId,
    required List<RoomGarmentSnapshot> items,
  });

  Future<void> deleteLook({
    required String roomCode,
    required String lookId,
  });

  Future<void> publishLookTryOnResult({
    required String roomCode,
    required String lookId,
    required RoomTryOnResult? preview,
    required List<RoomTryOnResult> cache,
  });

  Future<void> putItemOnBoard({
    required String roomCode,
    required RoomGarmentSnapshot item,
    required List<RoomGarmentSnapshot> nextBoardItems,
    required bool saveToRack,
  });

  Future<void> updateBoardItems({
    required String roomCode,
    required List<RoomGarmentSnapshot> boardItems,
  });

  Future<void> removeRackItem({
    required String roomCode,
    required String entryId,
    List<RoomGarmentSnapshot>? nextBoardItems,
  });

  Future<void> setVote({
    required String roomCode,
    required String lookId,
    required String uid,
    required RoomVote? vote,
  });

  Future<void> addComment({
    required String roomCode,
    required String authorUid,
    required String authorName,
    required String text,
    String? lookId,
  });

  Future<void> updateRoomSettings({
    required String roomCode,
    bool? allowGuestContribute,
    String? status,
  });

  Future<void> publishTryOnResult({
    required String roomCode,
    required RoomTryOnResult? preview,
    required List<RoomTryOnResult> cache,
  });
}

class FirestoreFittingRoomRepository implements FittingRoomRepository {
  FirestoreFittingRoomRepository({FirebaseFirestore? firestore})
    : _injected = firestore;

  final FirebaseFirestore? _injected;

  // Truy cập muộn để test không cần khởi tạo Firebase khi chưa dùng tới.
  FirebaseFirestore get _firestore => _injected ?? FirebaseFirestore.instance;

  CollectionReference<Map<String, dynamic>> get _rooms =>
      _firestore.collection('fittingRooms');

  DocumentReference<Map<String, dynamic>> _roomDoc(String roomCode) =>
      _rooms.doc(roomCode);

  CollectionReference<Map<String, dynamic>> _membersCol(String roomCode) =>
      _roomDoc(roomCode).collection('members');

  CollectionReference<Map<String, dynamic>> _rackCol(String roomCode) =>
      _roomDoc(roomCode).collection('rackItems');

  CollectionReference<Map<String, dynamic>> _looksCol(String roomCode) =>
      _roomDoc(roomCode).collection('looks');

  CollectionReference<Map<String, dynamic>> _votesCol(String roomCode) =>
      _roomDoc(roomCode).collection('votes');

  CollectionReference<Map<String, dynamic>> _commentsCol(String roomCode) =>
      _roomDoc(roomCode).collection('comments');

  String _safeName(AppUser user) {
    final raw = user.displayName?.trim();
    final chosen = (raw != null && raw.isNotEmpty) ? raw : user.greetingName;
    return chosen.length > 60 ? chosen.substring(0, 60) : chosen;
  }

  Future<List<FittingRoom>> _enrichHostedRooms(
    QuerySnapshot<Map<String, dynamic>> snap,
  ) {
    final list = snap.docs
        .map((doc) => FittingRoom.fromMap(doc.id, doc.data()))
        .where((room) => room.isOpen)
        .toList()
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return Future.wait(
      list.map((room) async {
        try {
          final looksSnap = await _looksCol(room.roomCode).get();
          final lookItems = looksSnap.docs.fold<int>(0, (acc, doc) {
            final rawItems = doc.data()['items'];
            return acc + (rawItems is List ? rawItems.length : 0);
          });
          return room.copyWith(
            activeLookCount: looksSnap.docs.length,
            totalGarmentCount: lookItems + room.boardItems.length,
          );
        } catch (_) {
          return room;
        }
      }),
    );
  }

  @override
  Stream<List<FittingRoom>> watchHostedOpenRooms(String uid) =>
      _rooms.where('hostUid', isEqualTo: uid).snapshots().asyncMap(_enrichHostedRooms);

  @override
  Future<List<FittingRoom>> loadHostedOpenRooms(String uid) async {
    final snap = await _rooms.where('hostUid', isEqualTo: uid).get();
    return _enrichHostedRooms(snap);
  }

  @override
  Future<FittingRoom> createRoom({
    required AppUser host,
    required String title,
    required bool allowGuestContribute,
  }) async {
    final now = DateTime.now();
    final hostName = _safeName(host);
    final cleanTitle = title.trim().isEmpty ? 'Phối đồ cuối tuần' : title.trim();
    final safeTitle = cleanTitle.length > 80
        ? cleanTitle.substring(0, 80)
        : cleanTitle;

    for (var attempt = 0; attempt < 6; attempt++) {
      final code = FittingRoomCode.generate();
      final room = FittingRoom(
        roomCode: code,
        hostUid: host.uid,
        hostName: hostName,
        title: safeTitle,
        allowGuestContribute: allowGuestContribute,
        status: 'open',
        createdAt: now,
        updatedAt: now,
      );
      final member = RoomMember(
        uid: host.uid,
        displayName: hostName,
        photoUrl: host.photoUrl,
        role: 'host',
        joinedAt: now,
        lastActiveAt: now,
      );

      final initialLook = RoomOutfitLook(
        id: 'look_1',
        title: 'Bộ #1',
        authorUid: host.uid,
        authorName: hostName,
        items: const [],
        tryOnPreview: null,
        frameX: 120,
        frameY: 110,
        createdAt: now,
        updatedAt: now,
      );

      final batch = _firestore.batch();
      batch.set(_roomDoc(code), room.toMap());
      batch.set(_membersCol(code).doc(host.uid), member.toMap());
      batch.set(_looksCol(code).doc(initialLook.id), initialLook.toMap());
      try {
        await batch.commit();
        return room;
      } on FirebaseException catch (error) {
        if (error.code == 'permission-denied' ||
            error.code == 'already-exists') {
          continue;
        }
        rethrow;
      }
    }

    throw const FittingRoomException(
      'Không thể tạo mã phòng lúc này. Vui lòng thử lại.',
    );
  }

  @override
  Future<FittingRoom> createRoomWithOutfits({
    required AppUser host,
    required String title,
    required List<PreloadedRoomOutfit> outfits,
    bool allowGuestContribute = true,
  }) async {
    final validOutfits = outfits
        .where((o) => o.garments.isNotEmpty)
        .take(5)
        .toList(growable: false);
    final room = await createRoom(
      host: host,
      title: title,
      allowGuestContribute: allowGuestContribute,
    );
    if (validOutfits.isEmpty) return room;

    final now = DateTime.now();
    final hostName = _safeName(host);
    final uniqueGarments = <String, RoomGarmentSnapshot>{};
    for (final outfit in validOutfits) {
      for (final garment in outfit.garments.take(FittingRoom.maxBoardItems)) {
        uniqueGarments.putIfAbsent(
          garment.id,
          () => RoomGarmentSnapshot.fromGarmentItem(
            garment,
            ownerUid: host.uid,
            ownerName: hostName,
            addedAt: now,
          ),
        );
      }
    }

    if (uniqueGarments.isNotEmpty) {
      final rackBatch = _firestore.batch();
      for (final snap in uniqueGarments.values) {
        rackBatch.set(_rackCol(room.roomCode).doc(snap.entryId), snap.toRackMap());
      }
      await rackBatch.commit();
    }

    for (var i = 0; i < validOutfits.length; i++) {
      final outfit = validOutfits[i];
      final trimmedTitle = outfit.title.trim();
      final fallbackTitle = 'Bộ #${i + 1}';
      final baseTitle = trimmedTitle.isEmpty ? fallbackTitle : trimmedTitle;
      final safeLookTitle =
          baseTitle.length > 40 ? baseTitle.substring(0, 40) : baseTitle;

      final positionedItems = <RoomGarmentSnapshot>[];
      for (final garment in outfit.garments.take(FittingRoom.maxBoardItems)) {
        final snap = RoomGarmentSnapshot.fromGarmentItem(
          garment,
          ownerUid: host.uid,
          ownerName: hostName,
          addedAt: now,
        );
        positionedItems.add(snap.withDefaultFrameSlot(positionedItems));
      }

      final origin = RoomGarmentSnapshot.defaultFramePosition(i);
      final lookId = 'look_${i + 1}';
      final itemsPayload = [
        for (final item in positionedItems) item.toBoardMap(),
      ];

      if (i == 0) {
        await _looksCol(room.roomCode).doc('look_1').update({
          'title': safeLookTitle,
          'frameX': origin.x,
          'frameY': origin.y,
          'items': itemsPayload,
          'updatedAt': Timestamp.fromDate(now),
        });
        continue;
      }

      final emptyLook = RoomOutfitLook(
        id: lookId,
        title: safeLookTitle,
        authorUid: host.uid,
        authorName: hostName,
        items: const [],
        tryOnPreview: null,
        frameX: origin.x,
        frameY: origin.y,
        createdAt: now,
        updatedAt: now,
      );
      await _looksCol(room.roomCode).doc(lookId).set(emptyLook.toMap());
      if (itemsPayload.isNotEmpty) {
        await _looksCol(room.roomCode).doc(lookId).update({
          'items': itemsPayload,
          'updatedAt': Timestamp.fromDate(now),
        });
      }
    }

    return room;
  }

  @override
  Future<FittingRoom> joinRoom({
    required String roomCode,
    required AppUser user,
  }) async {
    final now = DateTime.now();
    final memberRef = _membersCol(roomCode).doc(user.uid);
    final name = _safeName(user);

    DocumentSnapshot<Map<String, dynamic>>? existingRoomDoc;
    try {
      existingRoomDoc = await _roomDoc(roomCode).get();
    } on FirebaseException catch (error) {
      if (error.code != 'permission-denied') rethrow;
      existingRoomDoc = null;
    }

    if (existingRoomDoc != null) {
      if (!existingRoomDoc.exists || existingRoomDoc.data() == null) {
        throw const FittingRoomException(
          'Không tìm thấy phòng với mã này. Hãy kiểm tra lại mã 6 ký tự.',
        );
      }
      final room = FittingRoom.fromMap(
        existingRoomDoc.id,
        existingRoomDoc.data()!,
      );
      if (!room.isOpen) {
        throw const FittingRoomException(
          'Phòng thay đồ này đã được chủ phòng đóng.',
        );
      }

      final existingMember = await memberRef.get();
      final role = room.hostUid == user.uid ? 'host' : 'guest';
      if (existingMember.exists) {
        await memberRef.update({
          'displayName': name,
          'photoUrl': user.photoUrl,
          'lastActiveAt': Timestamp.fromDate(now),
        });
      } else {
        final member = RoomMember(
          uid: user.uid,
          displayName: name,
          photoUrl: user.photoUrl,
          role: role,
          joinedAt: now,
          lastActiveAt: now,
        );
        await memberRef.set(member.toMap());
      }
      return room;
    }

    // Join-first for new guests: firestore.rules enforces roomOpenAfter(roomCode)
    // when creating members/{uid} without exposing room contents beforehand.
    final guestMember = RoomMember(
      uid: user.uid,
      displayName: name,
      photoUrl: user.photoUrl,
      role: 'guest',
      joinedAt: now,
      lastActiveAt: now,
    );
    try {
      await memberRef.set(guestMember.toMap());
    } on FirebaseException catch (error) {
      if (error.code == 'permission-denied') {
        throw const FittingRoomException(
          'Không tìm thấy phòng hoặc phòng đã đóng. Hãy kiểm tra lại mã 6 ký tự.',
        );
      }
      rethrow;
    }

    final joinedDoc = await _roomDoc(roomCode).get();
    if (!joinedDoc.exists || joinedDoc.data() == null) {
      throw const FittingRoomException(
        'Không tìm thấy phòng với mã này. Hãy kiểm tra lại mã 6 ký tự.',
      );
    }
    return FittingRoom.fromMap(joinedDoc.id, joinedDoc.data()!);
  }

  @override
  Future<void> leaveRoom({required String roomCode, required String uid}) async {
    final roomSnap = await _roomDoc(roomCode).get();
    if (!roomSnap.exists || roomSnap.data() == null) return;
    final hostUid = (roomSnap.data()!['hostUid'] as String?) ?? '';
    if (hostUid != uid) {
      await _membersCol(roomCode).doc(uid).delete();
    }
  }

  @override
  Stream<FittingRoom?> watchRoom(String roomCode) {
    return _roomDoc(roomCode).snapshots().map((snap) {
      if (!snap.exists || snap.data() == null) return null;
      return FittingRoom.fromMap(snap.id, snap.data()!);
    });
  }

  @override
  Stream<List<RoomMember>> watchMembers(String roomCode) {
    return _membersCol(roomCode)
        .orderBy('joinedAt')
        .snapshots()
        .map(
          (snap) => snap.docs
              .map((doc) => RoomMember.fromMap(doc.id, doc.data()))
              .toList(growable: false),
        );
  }

  @override
  Stream<List<RoomGarmentSnapshot>> watchRackItems(String roomCode) {
    return _rackCol(roomCode)
        .orderBy('addedAt', descending: true)
        .snapshots()
        .map(
          (snap) => snap.docs
              .map((doc) => RoomGarmentSnapshot.fromMap(doc.data(), docId: doc.id))
              .toList(growable: false),
        );
  }

  @override
  Stream<List<RoomOutfitLook>> watchLooks(String roomCode) {
    return _looksCol(roomCode)
        .orderBy('createdAt')
        .snapshots()
        .map(
          (snap) => snap.docs
              .map((doc) => RoomOutfitLook.fromMap(doc.id, doc.data()))
              .toList(growable: false),
        );
  }

  @override
  Future<RoomOutfitLook> createLook({
    required String roomCode,
    required String lookId,
    required String title,
    required String authorUid,
    required String authorName,
    double? frameX,
    double? frameY,
  }) async {
    final now = DateTime.now();
    final cleanTitle = title.trim().isEmpty ? 'Bộ phối mới' : title.trim();
    final cleanAuthor = authorName.trim().isEmpty ? 'Thành viên' : authorName.trim();
    final look = RoomOutfitLook(
      id: lookId,
      title: cleanTitle.length > 40 ? cleanTitle.substring(0, 40) : cleanTitle,
      authorUid: authorUid,
      authorName: cleanAuthor.length > 60 ? cleanAuthor.substring(0, 60) : cleanAuthor,
      items: const [],
      tryOnPreview: null,
      frameX: frameX,
      frameY: frameY,
      createdAt: now,
      updatedAt: now,
    );
    await _looksCol(roomCode).doc(look.id).set(look.toMap());
    return look;
  }

  @override
  Future<void> updateLookPosition({
    required String roomCode,
    required String lookId,
    required double frameX,
    required double frameY,
  }) {
    return _looksCol(roomCode).doc(lookId).update({
      'frameX': frameX,
      'frameY': frameY,
      'updatedAt': Timestamp.now(),
    });
  }

  @override
  Future<void> transferItemBetweenLookAndScratchpad({
    required String roomCode,
    String? sourceLookId,
    List<RoomGarmentSnapshot>? nextSourceLookItems,
    String? targetLookId,
    List<RoomGarmentSnapshot>? nextTargetLookItems,
    List<RoomGarmentSnapshot>? nextBoardItems,
    RoomGarmentSnapshot? rackItemToSave,
  }) async {
    final batch = _firestore.batch();
    final now = Timestamp.now();
    if (rackItemToSave != null) {
      batch.set(_rackCol(roomCode).doc(rackItemToSave.entryId), rackItemToSave.toRackMap());
    }
    if (sourceLookId != null && nextSourceLookItems != null) {
      batch.update(_looksCol(roomCode).doc(sourceLookId), {
        'items': nextSourceLookItems.map((e) => e.toBoardMap()).toList(growable: false),
        'updatedAt': now,
      });
    }
    if (targetLookId != null && nextTargetLookItems != null) {
      batch.update(_looksCol(roomCode).doc(targetLookId), {
        'items': nextTargetLookItems.map((e) => e.toBoardMap()).toList(growable: false),
        'updatedAt': now,
      });
    }
    if (nextBoardItems != null) {
      batch.update(_roomDoc(roomCode), {
        'boardItems': nextBoardItems.map((e) => e.toBoardMap()).toList(growable: false),
        'updatedAt': now,
      });
    }
    await batch.commit();
  }

  @override
  Future<void> putItemOnLook({
    required String roomCode,
    required String lookId,
    required RoomGarmentSnapshot item,
    required List<RoomGarmentSnapshot> nextItems,
    required bool saveToRack,
  }) async {
    final batch = _firestore.batch();
    if (saveToRack) {
      batch.set(_rackCol(roomCode).doc(item.entryId), item.toRackMap());
    }
    batch.update(_looksCol(roomCode).doc(lookId), {
      'items': nextItems.map((e) => e.toBoardMap()).toList(growable: false),
      'updatedAt': Timestamp.now(),
    });
    await batch.commit();
  }

  @override
  Future<void> updateLookItems({
    required String roomCode,
    required String lookId,
    required List<RoomGarmentSnapshot> items,
  }) {
    return _looksCol(roomCode).doc(lookId).update({
      'items': items.map((e) => e.toBoardMap()).toList(growable: false),
      'updatedAt': Timestamp.now(),
    });
  }

  @override
  Future<void> deleteLook({
    required String roomCode,
    required String lookId,
  }) {
    return _looksCol(roomCode).doc(lookId).delete();
  }

  @override
  Future<void> publishLookTryOnResult({
    required String roomCode,
    required String lookId,
    required RoomTryOnResult? preview,
    required List<RoomTryOnResult> cache,
  }) async {
    final batch = _firestore.batch();
    batch.update(_looksCol(roomCode).doc(lookId), {
      'tryOnPreview': preview?.toMap(),
      'updatedAt': Timestamp.now(),
    });
    batch.update(_roomDoc(roomCode), {
      'tryOnPreview': preview?.toMap(),
      'tryOnCache': cache.map((e) => e.toMap()).toList(growable: false),
      'updatedAt': Timestamp.now(),
    });
    await batch.commit();
  }

  @override
  Stream<List<RoomVote>> watchVotes(String roomCode) {
    return _votesCol(roomCode).snapshots().map(
      (snap) => snap.docs
          .map((doc) => RoomVote.fromMap(doc.id, doc.data()))
          .toList(growable: false),
    );
  }

  @override
  Stream<List<RoomComment>> watchComments(String roomCode) {
    return _commentsCol(roomCode)
        .orderBy('createdAt', descending: true)
        .limit(40)
        .snapshots()
        .map(
          (snap) => snap.docs
              .map((doc) => RoomComment.fromMap(doc.id, doc.data()))
              .toList(growable: false),
        );
  }

  @override
  Future<void> putItemOnBoard({
    required String roomCode,
    required RoomGarmentSnapshot item,
    required List<RoomGarmentSnapshot> nextBoardItems,
    required bool saveToRack,
  }) async {
    final batch = _firestore.batch();
    if (saveToRack) {
      batch.set(_rackCol(roomCode).doc(item.entryId), item.toRackMap());
    }
    batch.update(_roomDoc(roomCode), {
      'boardItems': nextBoardItems.map((e) => e.toBoardMap()).toList(growable: false),
      'updatedAt': Timestamp.now(),
    });
    await batch.commit();
  }

  @override
  Future<void> updateBoardItems({
    required String roomCode,
    required List<RoomGarmentSnapshot> boardItems,
  }) {
    return _roomDoc(roomCode).update({
      'boardItems': boardItems.map((e) => e.toBoardMap()).toList(growable: false),
      'updatedAt': Timestamp.now(),
    });
  }

  @override
  Future<void> removeRackItem({
    required String roomCode,
    required String entryId,
    List<RoomGarmentSnapshot>? nextBoardItems,
  }) async {
    final batch = _firestore.batch();
    batch.delete(_rackCol(roomCode).doc(entryId));
    if (nextBoardItems != null) {
      batch.update(_roomDoc(roomCode), {
        'boardItems': nextBoardItems.map((e) => e.toBoardMap()).toList(growable: false),
        'updatedAt': Timestamp.now(),
      });
    }
    await batch.commit();
  }

  @override
  Future<void> setVote({
    required String roomCode,
    required String lookId,
    required String uid,
    required RoomVote? vote,
  }) {
    final ref = _votesCol(roomCode).doc('${lookId}_$uid');
    if (vote == null) {
      return ref.delete();
    }
    return ref.set(vote.toMap());
  }

  @override
  Future<void> addComment({
    required String roomCode,
    required String authorUid,
    required String authorName,
    required String text,
    String? lookId,
  }) {
    final cleanName = authorName.trim().isEmpty ? 'Thành viên' : authorName.trim();
    return _commentsCol(roomCode).add({
      'authorUid': authorUid,
      'authorName': cleanName.length > 60 ? cleanName.substring(0, 60) : cleanName,
      'text': text.trim(),
      if (lookId != null && lookId.trim().isNotEmpty) 'lookId': lookId.trim(),
      'createdAt': FieldValue.serverTimestamp(),
    });
  }

  @override
  Future<void> updateRoomSettings({
    required String roomCode,
    bool? allowGuestContribute,
    String? status,
  }) {
    final updates = <String, dynamic>{'updatedAt': Timestamp.now()};
    if (allowGuestContribute != null) {
      updates['allowGuestContribute'] = allowGuestContribute;
    }
    if (status != null) {
      updates['status'] = status;
    }
    return _roomDoc(roomCode).update(updates);
  }

  @override
  Future<void> publishTryOnResult({
    required String roomCode,
    required RoomTryOnResult? preview,
    required List<RoomTryOnResult> cache,
  }) {
    return _roomDoc(roomCode).update({
      'tryOnPreview': preview?.toMap(),
      'tryOnCache': cache.map((e) => e.toMap()).toList(growable: false),
      'updatedAt': Timestamp.now(),
    });
  }
}
