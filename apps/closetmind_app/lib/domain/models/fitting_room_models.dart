import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import 'garment_item.dart';

/// Generates, parses, and formats 6-character fitting room codes.
abstract final class FittingRoomCode {
  static const String webOrigin = 'https://closetmind-9980c.web.app';
  static const String _alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  static final Random _secureRandom = Random.secure();
  static final RegExp _exactPattern = RegExp(r'^[A-HJ-NP-Z2-9]{6}$');
  static final RegExp _webUriPattern = RegExp(
    r'/app/rooms/([A-HJ-NP-Z2-9]{6})(?:[/?#]|$)',
    caseSensitive: false,
  );
  static final RegExp _uriPattern = RegExp(
    r'fitting-room/([A-HJ-NP-Z2-9]{6})',
    caseSensitive: false,
  );
  static final RegExp _hashOrWordPattern = RegExp(
    r'(?:^|[\s#:])([A-HJ-NP-Z2-9]{6})(?=$|[\s.,;!?/])',
  );

  static String generate() {
    final buffer = StringBuffer();
    for (var i = 0; i < 6; i++) {
      buffer.write(_alphabet[_secureRandom.nextInt(_alphabet.length)]);
    }
    return buffer.toString();
  }

  static bool isValid(String code) => _exactPattern.hasMatch(code.trim().toUpperCase());

  /// Extracts a 6-char room code from raw input, `#CODE`, Web/app invite link, or pasted invite text.
  static String? extract(String raw) {
    final upper = raw.trim().toUpperCase();
    if (upper.isEmpty) return null;
    if (_exactPattern.hasMatch(upper)) return upper;

    final webMatch = _webUriPattern.firstMatch(upper);
    if (webMatch != null) return webMatch.group(1);

    final uriMatch = _uriPattern.firstMatch(upper);
    if (uriMatch != null) return uriMatch.group(1);

    final wordMatch = _hashOrWordPattern.firstMatch(upper);
    if (wordMatch != null) return wordMatch.group(1);

    return null;
  }

  static String inviteUri(String code) =>
      '$webOrigin/app/rooms/${code.trim().toUpperCase()}';

  static String inviteShareText(String code, String roomTitle) {
    final cleanTitle = roomTitle.trim().isEmpty ? 'Phòng thay đồ chung' : roomTitle.trim();
    return 'Mời bạn vào "$cleanTitle" trên ClosetMind!\nMã phòng: $code\nLink: ${inviteUri(code)}';
  }
}

typedef CanvasStickerLayout = ({
  double posX,
  double posY,
  double scale,
  int zIndex,
});

/// Lightweight public-safe garment snapshot shared inside a fitting room.
/// Never carries private fields (`price`, `wearCount`, `lastWornAt`, `isFavorite`).
@immutable
class RoomGarmentSnapshot {
  const RoomGarmentSnapshot({
    required this.entryId,
    required this.garmentId,
    required this.ownerUid,
    required this.ownerName,
    required this.name,
    required this.category,
    this.colors = const [],
    this.imageUrl,
    this.localAssetPath,
    this.posX,
    this.posY,
    this.scale,
    this.zIndex,
    required this.addedAt,
  });

  final String entryId;
  final String garmentId;
  final String ownerUid;
  final String ownerName;
  final String name;
  final String category;
  final List<String> colors;
  final String? imageUrl;
  final String? localAssetPath;
  final double? posX;
  final double? posY;
  final double? scale;
  final int? zIndex;
  final DateTime addedAt;

  RoomGarmentSnapshot copyWith({
    double? posX,
    double? posY,
    double? scale,
    int? zIndex,
    bool clearPosition = false,
  }) {
    return RoomGarmentSnapshot(
      entryId: entryId,
      garmentId: garmentId,
      ownerUid: ownerUid,
      ownerName: ownerName,
      name: name,
      category: category,
      colors: colors,
      imageUrl: imageUrl,
      localAssetPath: localAssetPath,
      posX: clearPosition ? null : (posX ?? this.posX),
      posY: clearPosition ? null : (posY ?? this.posY),
      scale: clearPosition ? null : (scale ?? this.scale),
      zIndex: clearPosition ? null : (zIndex ?? this.zIndex),
      addedAt: addedAt,
    );
  }

  /// Computes a clean anatomical default slot inside an Outfit Frame (0.0..1.0).
  static ({double x, double y}) defaultFramePosition(int index) {
    final safeIdx = max(0, index);
    return (
      x: 120.0 + (safeIdx % 3) * 356.0,
      y: 110.0 + (safeIdx ~/ 3) * 520.0,
    );
  }

  RoomGarmentSnapshot withDefaultFrameSlot(
    List<RoomGarmentSnapshot> existing,
  ) {
    if (posX != null && posY != null) return this;
    final slot = defaultFrameSlotFor(category, existing: existing);
    return copyWith(
      posX: slot.posX,
      posY: slot.posY,
      scale: scale ?? slot.scale,
      zIndex: zIndex ?? slot.zIndex,
    );
  }

  static CanvasStickerLayout defaultFrameSlotFor(
    String category, {
    List<RoomGarmentSnapshot> existing = const [],
  }) {
    final cat = category.trim().toLowerCase();
    switch (cat) {
      case 'top':
        return (posX: 0.50, posY: 0.27, scale: 1.0, zIndex: 2);
      case 'outerwear':
        final hasTop = existing.any(
          (e) => e.category.trim().toLowerCase() == 'top',
        );
        return hasTop
            ? (posX: 0.62, posY: 0.30, scale: 1.02, zIndex: 3)
            : (posX: 0.50, posY: 0.28, scale: 1.0, zIndex: 3);
      case 'dress':
        return (posX: 0.50, posY: 0.46, scale: 1.15, zIndex: 2);
      case 'bottom':
      case 'pants':
      case 'skirt':
        return (posX: 0.50, posY: 0.67, scale: 1.0, zIndex: 1);
      case 'shoes':
        return (posX: 0.76, posY: 0.84, scale: 0.76, zIndex: 4);
      default:
        var x = 0.22;
        var y = 0.52;
        for (var attempt = 0; attempt < 3; attempt++) {
          final overlaps = existing.any((e) {
            final ex = e.posX;
            final ey = e.posY;
            if (ex == null || ey == null) return false;
            return (ex - x).abs() < 0.08 && (ey - y).abs() < 0.08;
          });
          if (!overlaps) break;
          y = (y + 0.06).clamp(0.14, 0.86);
        }
        return (posX: x, posY: y, scale: 0.72, zIndex: 5);
    }
  }

  factory RoomGarmentSnapshot.fromGarmentItem(
    GarmentItem item, {
    required String ownerUid,
    required String ownerName,
    DateTime? addedAt,
  }) {
    final cleanOwner = ownerName.trim().isEmpty ? 'Thành viên' : ownerName.trim();
    return RoomGarmentSnapshot(
      entryId: '${ownerUid}_${item.id}',
      garmentId: item.id,
      ownerUid: ownerUid,
      ownerName: cleanOwner.length > 60 ? cleanOwner.substring(0, 60) : cleanOwner,
      name: item.name,
      category: item.category,
      colors: item.colors.take(10).toList(growable: false),
      imageUrl: item.imageUrl,
      localAssetPath: item.localAssetPath,
      addedAt: addedAt ?? DateTime.now(),
    );
  }

  /// Converts back to a lightweight [GarmentItem] for reusing [GarmentImage] and [TryOnImageLoader].
  GarmentItem toTempGarmentItem() {
    return GarmentItem(
      id: garmentId,
      name: name,
      category: category,
      colors: colors,
      imageUrl: imageUrl,
      localAssetPath: localAssetPath,
      createdAt: addedAt,
      updatedAt: addedAt,
    );
  }

  Map<String, dynamic> toBoardMap() {
    final safePosX =
        posX != null && posX!.isFinite ? posX!.clamp(0.0, 2400.0) : null;
    final safePosY =
        posY != null && posY!.isFinite ? posY!.clamp(0.0, 1800.0) : null;
    final safeScale =
        scale != null && scale!.isFinite ? scale!.clamp(0.4, 2.0) : null;
    final safeZ = zIndex?.clamp(0, 100);
    return {
      'entryId': entryId,
      'garmentId': garmentId,
      'ownerUid': ownerUid,
      'ownerName': ownerName,
      'name': name,
      'category': category,
      'colors': colors,
      'imageUrl': imageUrl,
      'localAssetPath': localAssetPath,
      'posX': ?safePosX,
      'posY': ?safePosY,
      'scale': ?safeScale,
      'zIndex': ?safeZ,
    };
  }

  Map<String, dynamic> toRackMap() {
    // Only the 10 fields permitted by isValidRackItem in firestore.rules.
    return {
      'entryId': entryId,
      'garmentId': garmentId,
      'ownerUid': ownerUid,
      'ownerName': ownerName,
      'name': name,
      'category': category,
      'colors': colors,
      'imageUrl': imageUrl,
      'localAssetPath': localAssetPath,
      'addedAt': Timestamp.fromDate(addedAt),
    };
  }

  factory RoomGarmentSnapshot.fromMap(Map<String, dynamic> map, {String? docId}) {
    final rawColors = map['colors'];
    final colors = rawColors is List
        ? rawColors.whereType<String>().map((e) => e.trim()).where((e) => e.isNotEmpty).toList(growable: false)
        : const <String>[];
    return RoomGarmentSnapshot(
      entryId: (map['entryId'] as String?)?.trim() ?? docId ?? '',
      garmentId: (map['garmentId'] as String?)?.trim() ?? '',
      ownerUid: (map['ownerUid'] as String?)?.trim() ?? '',
      ownerName: (map['ownerName'] as String?)?.trim() ?? 'Thành viên',
      name: (map['name'] as String?)?.trim() ?? '',
      category: (map['category'] as String?)?.trim().toLowerCase() ?? 'top',
      colors: colors,
      imageUrl: map['imageUrl'] as String?,
      localAssetPath: map['localAssetPath'] as String?,
      posX: (map['posX'] as num?)?.toDouble(),
      posY: (map['posY'] as num?)?.toDouble(),
      scale: (map['scale'] as num?)?.toDouble(),
      zIndex: (map['zIndex'] as num?)?.toInt(),
      addedAt: _readTimestamp(map['addedAt']) ?? DateTime.now(),
    );
  }
}

@immutable
class RoomTryOnResult {
  const RoomTryOnResult({
    required this.cacheKey,
    required this.garmentEntryId,
    required this.garmentName,
    required this.personMode,
    this.modelPresetId,
    required this.resultImageUrl,
    this.resultPublicId,
    required this.createdByUid,
    required this.createdAt,
  });

  final String cacheKey;
  final String garmentEntryId;
  final String garmentName;
  final String personMode; // 'standardModel' | 'personalPhoto'
  final String? modelPresetId;
  final String resultImageUrl;
  final String? resultPublicId;
  final String createdByUid;
  final DateTime createdAt;

  Map<String, dynamic> toMap() {
    return {
      'cacheKey': cacheKey,
      'garmentEntryId': garmentEntryId,
      'garmentName': garmentName,
      'personMode': personMode,
      'modelPresetId': modelPresetId,
      'resultImageUrl': resultImageUrl,
      'resultPublicId': resultPublicId,
      'createdByUid': createdByUid,
      'createdAt': Timestamp.fromDate(createdAt),
    };
  }

  factory RoomTryOnResult.fromMap(Map<String, dynamic> map) {
    return RoomTryOnResult(
      cacheKey: (map['cacheKey'] as String?)?.trim() ?? '',
      garmentEntryId: (map['garmentEntryId'] as String?)?.trim() ?? '',
      garmentName: (map['garmentName'] as String?)?.trim() ?? '',
      personMode: (map['personMode'] as String?)?.trim() ?? 'standardModel',
      modelPresetId: (map['modelPresetId'] as String?)?.trim(),
      resultImageUrl: (map['resultImageUrl'] as String?)?.trim() ?? '',
      resultPublicId: (map['resultPublicId'] as String?)?.trim(),
      createdByUid: (map['createdByUid'] as String?)?.trim() ?? '',
      createdAt: _readTimestamp(map['createdAt']) ?? DateTime.now(),
    );
  }
}

@immutable
class RoomOutfitLook {
  const RoomOutfitLook({
    required this.id,
    required this.title,
    required this.authorUid,
    required this.authorName,
    this.items = const [],
    this.tryOnPreview,
    this.frameX,
    this.frameY,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String title;
  final String authorUid;
  final String authorName;
  final List<RoomGarmentSnapshot> items;
  final RoomTryOnResult? tryOnPreview;
  final double? frameX;
  final double? frameY;
  final DateTime createdAt;
  final DateTime updatedAt;

  static ({double x, double y}) defaultFramePosition(int index) {
    final safeIdx = index < 0 ? 0 : index;
    return (
      x: 120.0 + (safeIdx % 3) * 356.0,
      y: 110.0 + (safeIdx ~/ 3) * 520.0,
    );
  }

  String get signature {
    if (items.isEmpty) return '';
    final ids = items.map((e) => e.entryId).toList()..sort();
    return ids.join('|');
  }

  RoomOutfitLook copyWith({
    String? title,
    List<RoomGarmentSnapshot>? items,
    RoomTryOnResult? tryOnPreview,
    bool clearTryOnPreview = false,
    double? frameX,
    double? frameY,
    DateTime? updatedAt,
  }) {
    return RoomOutfitLook(
      id: id,
      title: title ?? this.title,
      authorUid: authorUid,
      authorName: authorName,
      items: items ?? this.items,
      tryOnPreview: clearTryOnPreview ? null : (tryOnPreview ?? this.tryOnPreview),
      frameX: frameX ?? this.frameX,
      frameY: frameY ?? this.frameY,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'title': title,
      'authorUid': authorUid,
      'authorName': authorName,
      'items': items.map((e) => e.toBoardMap()).toList(growable: false),
      'tryOnPreview': tryOnPreview?.toMap(),
      if (frameX != null) 'frameX': frameX,
      if (frameY != null) 'frameY': frameY,
      'createdAt': Timestamp.fromDate(createdAt),
      'updatedAt': Timestamp.fromDate(updatedAt),
    };
  }

  factory RoomOutfitLook.fromMap(String docId, Map<String, dynamic> map) {
    final rawItems = map['items'];
    final items = rawItems is List
        ? rawItems
            .whereType<Map>()
            .map((e) => RoomGarmentSnapshot.fromMap(Map<String, dynamic>.from(e)))
            .toList(growable: false)
        : const <RoomGarmentSnapshot>[];

    final rawPreview = map['tryOnPreview'];
    final preview = rawPreview is Map
        ? RoomTryOnResult.fromMap(Map<String, dynamic>.from(rawPreview))
        : null;

    return RoomOutfitLook(
      id: (map['id'] as String?)?.trim().isNotEmpty == true
          ? (map['id'] as String).trim()
          : docId,
      title: (map['title'] as String?)?.trim().isNotEmpty == true
          ? (map['title'] as String).trim()
          : 'Bộ #1',
      authorUid: (map['authorUid'] as String?)?.trim() ?? '',
      authorName: (map['authorName'] as String?)?.trim() ?? 'Thành viên',
      items: items,
      tryOnPreview: preview,
      frameX: (map['frameX'] as num?)?.toDouble(),
      frameY: (map['frameY'] as num?)?.toDouble(),
      createdAt: _readTimestamp(map['createdAt']) ?? DateTime.now(),
      updatedAt: _readTimestamp(map['updatedAt']) ?? DateTime.now(),
    );
  }
}

@immutable
class PreloadedRoomOutfit {
  const PreloadedRoomOutfit({
    required this.title,
    required this.garments,
  });

  final String title;
  final List<GarmentItem> garments;
}

@immutable
class FittingRoom {
  const FittingRoom({
    required this.roomCode,
    required this.hostUid,
    required this.hostName,
    required this.title,
    this.allowGuestContribute = true,
    this.status = 'open',
    this.boardItems = const [],
    this.tryOnPreview,
    this.tryOnCache = const [],
    this.activeLookCount,
    this.totalGarmentCount,
    required this.createdAt,
    required this.updatedAt,
  });

  static const int maxBoardItems = 6;
  static const int maxScratchpadItems = 10;
  static const int maxLooks = 6;
  static const int maxTryOnCache = 5;

  final String roomCode;
  final String hostUid;
  final String hostName;
  final String title;
  final bool allowGuestContribute;
  final String status; // 'open' | 'closed'
  final List<RoomGarmentSnapshot> boardItems;
  final RoomTryOnResult? tryOnPreview;
  final List<RoomTryOnResult> tryOnCache;
  // In-memory only (not serialized to Firestore).
  final int? activeLookCount;
  final int? totalGarmentCount;
  final DateTime createdAt;
  final DateTime updatedAt;

  bool get isOpen => status == 'open';

  String get lobbySummaryLabel {
    if (activeLookCount != null && totalGarmentCount != null) {
      return 'Mã #$roomCode · $activeLookCount bộ · $totalGarmentCount món';
    }
    return 'Mã #$roomCode · ${boardItems.length} món trên bảng';
  }

  String get boardSignature {
    if (boardItems.isEmpty) return '';
    final ids = boardItems.map((e) => e.entryId).toList()..sort();
    return ids.join('|');
  }

  FittingRoom copyWith({
    String? title,
    bool? allowGuestContribute,
    String? status,
    List<RoomGarmentSnapshot>? boardItems,
    RoomTryOnResult? tryOnPreview,
    bool clearTryOnPreview = false,
    List<RoomTryOnResult>? tryOnCache,
    int? activeLookCount,
    int? totalGarmentCount,
    DateTime? updatedAt,
  }) {
    return FittingRoom(
      roomCode: roomCode,
      hostUid: hostUid,
      hostName: hostName,
      title: title ?? this.title,
      allowGuestContribute: allowGuestContribute ?? this.allowGuestContribute,
      status: status ?? this.status,
      boardItems: boardItems ?? this.boardItems,
      tryOnPreview: clearTryOnPreview ? null : (tryOnPreview ?? this.tryOnPreview),
      tryOnCache: tryOnCache ?? this.tryOnCache,
      activeLookCount: activeLookCount ?? this.activeLookCount,
      totalGarmentCount: totalGarmentCount ?? this.totalGarmentCount,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'roomCode': roomCode,
      'hostUid': hostUid,
      'hostName': hostName,
      'title': title,
      'allowGuestContribute': allowGuestContribute,
      'status': status,
      'boardItems': boardItems.map((e) => e.toBoardMap()).toList(growable: false),
      'tryOnPreview': tryOnPreview?.toMap(),
      'tryOnCache': tryOnCache.map((e) => e.toMap()).toList(growable: false),
      'createdAt': Timestamp.fromDate(createdAt),
      'updatedAt': Timestamp.fromDate(updatedAt),
    };
  }

  factory FittingRoom.fromMap(String docId, Map<String, dynamic> map) {
    final rawBoard = map['boardItems'];
    final boardItems = rawBoard is List
        ? rawBoard
            .whereType<Map>()
            .map((e) => RoomGarmentSnapshot.fromMap(Map<String, dynamic>.from(e)))
            .toList(growable: false)
        : const <RoomGarmentSnapshot>[];

    final rawPreview = map['tryOnPreview'];
    final preview = rawPreview is Map
        ? RoomTryOnResult.fromMap(Map<String, dynamic>.from(rawPreview))
        : null;

    final rawCache = map['tryOnCache'];
    final cache = rawCache is List
        ? rawCache
            .whereType<Map>()
            .map((e) => RoomTryOnResult.fromMap(Map<String, dynamic>.from(e)))
            .toList(growable: false)
        : const <RoomTryOnResult>[];

    return FittingRoom(
      roomCode: (map['roomCode'] as String?)?.trim().toUpperCase() ?? docId,
      hostUid: (map['hostUid'] as String?)?.trim() ?? '',
      hostName: (map['hostName'] as String?)?.trim() ?? 'Chủ phòng',
      title: (map['title'] as String?)?.trim() ?? 'Phòng thay đồ chung',
      allowGuestContribute: map['allowGuestContribute'] as bool? ?? true,
      status: (map['status'] as String?)?.trim() ?? 'open',
      boardItems: boardItems,
      tryOnPreview: preview,
      tryOnCache: cache,
      createdAt: _readTimestamp(map['createdAt']) ?? DateTime.now(),
      updatedAt: _readTimestamp(map['updatedAt']) ?? DateTime.now(),
    );
  }
}

@immutable
class RoomMember {
  const RoomMember({
    required this.uid,
    required this.displayName,
    this.photoUrl,
    required this.role,
    required this.joinedAt,
    required this.lastActiveAt,
  });

  final String uid;
  final String displayName;
  final String? photoUrl;
  final String role; // 'host' | 'guest'
  final DateTime joinedAt;
  final DateTime lastActiveAt;

  bool get isHost => role == 'host';

  Map<String, dynamic> toMap() {
    return {
      'uid': uid,
      'displayName': displayName,
      'photoUrl': photoUrl,
      'role': role,
      'joinedAt': Timestamp.fromDate(joinedAt),
      'lastActiveAt': Timestamp.fromDate(lastActiveAt),
    };
  }

  factory RoomMember.fromMap(String docId, Map<String, dynamic> map) {
    return RoomMember(
      uid: (map['uid'] as String?)?.trim() ?? docId,
      displayName: (map['displayName'] as String?)?.trim() ?? 'Thành viên',
      photoUrl: map['photoUrl'] as String?,
      role: (map['role'] as String?)?.trim() ?? 'guest',
      joinedAt: _readTimestamp(map['joinedAt']) ?? DateTime.now(),
      lastActiveAt: _readTimestamp(map['lastActiveAt']) ?? DateTime.now(),
    );
  }
}

@immutable
class RoomVote {
  const RoomVote({
    this.lookId = '',
    required this.uid,
    required this.displayName,
    required this.reaction,
    required this.boardSignature,
    required this.updatedAt,
  });

  final String lookId;
  final String uid;
  final String displayName;
  final String reaction; // 'heart' | 'fire'
  final String boardSignature;
  final DateTime updatedAt;

  String get docId => '${lookId}_$uid';

  Map<String, dynamic> toMap() {
    return {
      'lookId': lookId,
      'uid': uid,
      'displayName': displayName,
      'reaction': reaction,
      'boardSignature': boardSignature,
      'updatedAt': Timestamp.fromDate(updatedAt),
    };
  }

  factory RoomVote.fromMap(String docId, Map<String, dynamic> map) {
    return RoomVote(
      lookId: (map['lookId'] as String?)?.trim() ?? '',
      uid: (map['uid'] as String?)?.trim() ?? docId,
      displayName: (map['displayName'] as String?)?.trim() ?? 'Thành viên',
      reaction: (map['reaction'] as String?)?.trim() ?? 'heart',
      boardSignature: (map['boardSignature'] as String?) ?? '',
      updatedAt: _readTimestamp(map['updatedAt']) ?? DateTime.now(),
    );
  }
}

@immutable
class RoomComment {
  const RoomComment({
    required this.id,
    required this.authorUid,
    required this.authorName,
    required this.text,
    this.lookId,
    required this.createdAt,
  });

  final String id;
  final String authorUid;
  final String authorName;
  final String text;
  final String? lookId;
  final DateTime createdAt;

  Map<String, dynamic> toMap() {
    return {
      'authorUid': authorUid,
      'authorName': authorName,
      'text': text,
      if (lookId != null) 'lookId': lookId,
      'createdAt': Timestamp.fromDate(createdAt),
    };
  }

  factory RoomComment.fromMap(String docId, Map<String, dynamic> map) {
    final rawLookId = (map['lookId'] as String?)?.trim();
    return RoomComment(
      id: docId,
      authorUid: (map['authorUid'] as String?)?.trim() ?? '',
      authorName: (map['authorName'] as String?)?.trim() ?? 'Thành viên',
      text: (map['text'] as String?)?.trim() ?? '',
      lookId: rawLookId != null && rawLookId.isNotEmpty ? rawLookId : null,
      createdAt: _readTimestamp(map['createdAt']) ?? DateTime.now(),
    );
  }
}

DateTime? _readTimestamp(Object? raw) {
  if (raw == null) return null;
  if (raw is Timestamp) return raw.toDate();
  if (raw is DateTime) return raw;
  if (raw is String) return DateTime.tryParse(raw);
  return null;
}
