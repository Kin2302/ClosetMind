import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:http_parser/http_parser.dart';

import '../../../../data/repositories/auth_repository.dart';
import '../../../../data/repositories/fitting_room_repository.dart';
import '../../../../data/services/closet_api_client.dart';
import '../../../../data/services/cloudinary_media_service.dart';
import '../../../../data/services/gallery_saver_service.dart';
import '../../../../data/services/garment_photo_picker.dart';
import '../../../../data/services/try_on_service.dart';
import '../../../../domain/models/fitting_room_models.dart';
import '../../../../domain/models/garment_item.dart';
import '../../try_on/view_models/try_on_view_model.dart';

class FittingRoomViewModel extends ChangeNotifier {
  FittingRoomViewModel({
    required this._repository,
    required this._tryOnService,
    required this._imageLoader,
    required this._mediaUploadService,
    required this._photoPicker,
    GallerySaverService? gallerySaver,
  }) : _gallerySaver = gallerySaver ?? MethodChannelGallerySaverService();

  final FittingRoomRepository _repository;
  final TryOnService _tryOnService;
  final TryOnImageLoader _imageLoader;
  final MediaUploadService _mediaUploadService;
  final GarmentPhotoPicker _photoPicker;
  final GallerySaverService _gallerySaver;

  AppUser? _user;
  List<GarmentItem> _localItems = const [];
  List<FittingRoom> _hostedRooms = const [];
  bool _isLoadingLobby = false;
  bool _isBusy = false;
  String? _errorMessage;
  String? _noticeMessage;
  String? _closingBySelfCode;
  String? _pendingInviteCode;
  bool _pendingOpenInviteSheet = false;

  FittingRoom? _activeRoom;
  List<RoomMember> _members = const [];
  List<RoomGarmentSnapshot> _rackItems = const [];
  List<RoomOutfitLook> _looks = const [];
  String? _activeLookId;
  List<RoomVote> _votes = const [];
  List<RoomComment> _comments = const [];

  StreamSubscription<FittingRoom?>? _roomSub;
  StreamSubscription<List<RoomMember>>? _membersSub;
  StreamSubscription<List<RoomGarmentSnapshot>>? _rackSub;
  StreamSubscription<List<RoomOutfitLook>>? _looksSub;
  StreamSubscription<List<RoomVote>>? _votesSub;
  StreamSubscription<List<RoomComment>>? _commentsSub;

  // Layer 2 Try-On state (host-only execution)
  TryOnPersonMode _tryOnMode = TryOnPersonMode.standardModel;
  TryOnModelPreset _selectedModel = kStandardTryOnModels.first;
  PickedPhoto? _personalPhoto;
  bool _consentAiTemp = false;
  bool _consentShareToRoom = false;
  TryOnProgressStage _tryOnStage = TryOnProgressStage.idle;
  bool _tryOnFromCache = false;
  Uint8List? _lastBeforeBytes;
  Uint8List? _lastResultBytes;
  String? _lastResultKey;
  int _tryOnSeq = 0;

  AppUser? get currentUser => _user;
  List<GarmentItem> get localItems => _localItems;
  List<FittingRoom> get hostedRooms => _hostedRooms;
  bool get isLoadingLobby => _isLoadingLobby;
  bool get isBusy => _isBusy;
  String? get errorMessage => _errorMessage;
  String? get noticeMessage => _noticeMessage;
  String? get pendingInviteCode => _pendingInviteCode;
  bool get pendingOpenInviteSheet => _pendingOpenInviteSheet;

  bool consumePendingOpenInviteSheet() {
    if (!_pendingOpenInviteSheet) return false;
    _pendingOpenInviteSheet = false;
    return true;
  }

  void queuePendingInviteCode(String rawInput) {
    final code = FittingRoomCode.extract(rawInput);
    if (code == null || _pendingInviteCode == code) return;
    _pendingInviteCode = code;
    notifyListeners();
  }

  String? consumePendingInviteCode() {
    final code = _pendingInviteCode;
    _pendingInviteCode = null;
    return code;
  }

  void clearPendingInviteCode() {
    if (_pendingInviteCode == null) return;
    _pendingInviteCode = null;
    notifyListeners();
  }

  FittingRoom? get activeRoom => _activeRoom;
  List<RoomMember> get members => _members;
  List<RoomGarmentSnapshot> get rackItems => _rackItems;
  List<RoomVote> get votes => _votes;
  List<RoomComment> get comments => _comments;

  List<RoomOutfitLook> get looks {
    if (_looks.isNotEmpty) return _looks;
    final room = _activeRoom;
    if (room == null) return const [];
    return [
      RoomOutfitLook(
        id: 'look_1',
        title: 'Bộ #1',
        authorUid: room.hostUid,
        authorName: room.hostName,
        items: room.boardItems,
        tryOnPreview: room.tryOnPreview,
        createdAt: room.createdAt,
        updatedAt: room.updatedAt,
      ),
    ];
  }

  RoomOutfitLook? get activeLook {
    final all = looks;
    if (all.isEmpty) return null;
    if (_activeLookId != null) {
      for (final look in all) {
        if (look.id == _activeLookId) return look;
      }
    }
    return all.first;
  }

  int get activeLookIndex {
    final current = activeLook;
    if (current == null) return 0;
    final idx = looks.indexWhere((e) => e.id == current.id);
    return idx == -1 ? 0 : idx;
  }

  bool get canCreateLook =>
      _activeRoom != null &&
      _activeRoom!.isOpen &&
      looks.length < FittingRoom.maxLooks;

  bool canDeleteLook(RoomOutfitLook look) {
    final room = _activeRoom;
    final uid = _user?.uid;
    if (room == null || !room.isOpen || uid == null) return false;
    if (looks.length <= 1) return false;
    return isHost || look.authorUid == uid;
  }

  String? get leadingLookId {
    final all = looks;
    if (all.isEmpty) return null;
    String? bestId;
    var bestScore = 0;
    for (final look in all) {
      final score = totalVotesForLook(look);
      if (score > bestScore) {
        bestScore = score;
        bestId = look.id;
      }
    }
    return bestScore > 0 ? bestId : null;
  }

  bool get isHost =>
      _user != null && _activeRoom != null && _activeRoom!.hostUid == _user!.uid;

  bool get canContributeFromOwnCloset =>
      _activeRoom != null &&
      _activeRoom!.isOpen &&
      (isHost || _activeRoom!.allowGuestContribute);

  List<RoomGarmentSnapshot> get boardItems => activeLook?.items ?? const [];

  List<RoomGarmentSnapshot> get scratchpadItems =>
      _looks.isNotEmpty ? (_activeRoom?.boardItems ?? const []) : const [];

  List<RoomComment> commentsForLook(String lookId) =>
      _comments.where((c) => c.lookId == lookId).toList(growable: false);

  String get currentBoardSignature => activeLook?.signature ?? '';

  List<RoomVote> votesForLook(RoomOutfitLook look) {
    final sig = look.signature;
    return _votes
        .where(
          (v) =>
              (v.lookId == look.id || (v.lookId.isEmpty && look.id == 'look_1')) &&
              v.boardSignature == sig,
        )
        .toList(growable: false);
  }

  int heartCountForLook(RoomOutfitLook look) =>
      votesForLook(look).where((v) => v.reaction == 'heart').length;

  int fireCountForLook(RoomOutfitLook look) =>
      votesForLook(look).where((v) => v.reaction == 'fire').length;

  int totalVotesForLook(RoomOutfitLook look) => votesForLook(look).length;

  String? myReactionForLook(RoomOutfitLook look) {
    final uid = _user?.uid;
    if (uid == null) return null;
    for (final vote in votesForLook(look)) {
      if (vote.uid == uid) return vote.reaction;
    }
    return null;
  }

  List<RoomVote> get currentBoardVotes {
    final look = activeLook;
    return look == null ? const [] : votesForLook(look);
  }

  int get heartCount =>
      currentBoardVotes.where((v) => v.reaction == 'heart').length;

  int get fireCount =>
      currentBoardVotes.where((v) => v.reaction == 'fire').length;

  String? get myReaction {
    final look = activeLook;
    return look == null ? null : myReactionForLook(look);
  }

  List<RoomGarmentSnapshot> get supportedBoardItemsForTryOn => boardItems
      .where((e) => TryOnService.mapOutfitCategory(e.category) != null)
      .toList(growable: false);

  TryOnPersonMode get tryOnMode => _tryOnMode;
  TryOnModelPreset get selectedModel => _selectedModel;
  PickedPhoto? get personalPhoto => _personalPhoto;
  bool get consentAiTemp => _consentAiTemp;
  bool get consentShareToRoom => _consentShareToRoom;
  TryOnProgressStage get tryOnStage => _tryOnStage;
  bool get isTryOnRunning =>
      _tryOnStage == TryOnProgressStage.preparingImages ||
      _tryOnStage == TryOnProgressStage.processingGpu;
  bool get tryOnFromCache => _tryOnFromCache;
  Uint8List? get lastBeforeBytes => _lastBeforeBytes;
  Uint8List? get lastResultBytes => _lastResultBytes;
  String? get lastResultKey => _lastResultKey;

  bool get canRunSharedTryOn {
    if (!isHost || _activeRoom == null || !_activeRoom!.isOpen) return false;
    if (isTryOnRunning || supportedBoardItemsForTryOn.isEmpty) return false;
    if (_tryOnMode == TryOnPersonMode.standardModel) return true;
    return _personalPhoto != null && _consentAiTemp && _consentShareToRoom;
  }

  String get _displayName {
    final user = _user;
    if (user == null) return 'Thành viên';
    final raw = user.displayName?.trim();
    final name = (raw != null && raw.isNotEmpty) ? raw : user.greetingName;
    return name.length > 60 ? name.substring(0, 60) : name;
  }

  Future<void> detachRealtime() async {
    final subs = [
      _roomSub,
      _membersSub,
      _rackSub,
      _looksSub,
      _votesSub,
      _commentsSub,
    ];
    _roomSub = null;
    _membersSub = null;
    _rackSub = null;
    _looksSub = null;
    _votesSub = null;
    _commentsSub = null;
    await Future.wait(
      subs.whereType<StreamSubscription<dynamic>>().map((s) => s.cancel()),
    );
  }

  void bindUser(AppUser? user) {
    if (_user?.uid == user?.uid) {
      _user = user;
      if (user != null && _activeRoom != null && _roomSub == null) {
        _enterRoom(_activeRoom!);
      }
      return;
    }
    _user = user;
    _tryOnSeq++;
    _cancelSubscriptions();
    _activeRoom = null;
    _hostedRooms = const [];
    _members = const [];
    _rackItems = const [];
    _looks = const [];
    _activeLookId = null;
    _votes = const [];
    _comments = const [];
    _resetTryOnState();
    _errorMessage = null;
    _noticeMessage = null;
    _closingBySelfCode = null;
    _pendingOpenInviteSheet = false;
    notifyListeners();
  }

  void _clearActiveRoomLocalState() {
    _tryOnSeq++;
    _cancelSubscriptions();
    _activeRoom = null;
    _members = const [];
    _rackItems = const [];
    _looks = const [];
    _activeLookId = null;
    _votes = const [];
    _comments = const [];
    _resetTryOnState();
  }

  void updateLocalItems(List<GarmentItem> items) {
    if (identical(items, _localItems)) return;
    _localItems = items;
    notifyListeners();
  }

  void clearError() {
    if (_errorMessage == null) return;
    _errorMessage = null;
    notifyListeners();
  }

  void clearNotice() {
    if (_noticeMessage == null) return;
    _noticeMessage = null;
    notifyListeners();
  }

  Future<void> loadHostedRooms() async {
    final uid = _user?.uid;
    if (uid == null || _isLoadingLobby) return;
    _isLoadingLobby = true;
    notifyListeners();
    try {
      _hostedRooms = await _repository.loadHostedOpenRooms(uid);
    } catch (_) {
      // Giữ im lặng khi tải danh sách phòng nền để không chặn người dùng nhập mã.
    } finally {
      _isLoadingLobby = false;
      notifyListeners();
    }
  }

  Future<bool> createRoom({
    required String title,
    bool allowGuestContribute = true,
  }) async {
    final user = _user;
    if (user == null) {
      _errorMessage = 'Vui lòng đăng nhập để tạo phòng thay đồ chung.';
      notifyListeners();
      return false;
    }
    if (_isBusy) return false;

    _isBusy = true;
    _errorMessage = null;
    _noticeMessage = null;
    notifyListeners();

    try {
      final room = await _repository.createRoom(
        host: user,
        title: title,
        allowGuestContribute: allowGuestContribute,
      );
      _enterRoom(room);
      unawaited(loadHostedRooms());
      return true;
    } on FittingRoomException catch (e) {
      _errorMessage = e.message;
      return false;
    } catch (_) {
      _errorMessage = 'Không thể tạo phòng lúc này. Vui lòng thử lại.';
      return false;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  Future<FittingRoom?> createRoomWithOutfits({
    required String title,
    required List<PreloadedRoomOutfit> outfits,
    bool allowGuestContribute = true,
    bool openInviteOnEnter = true,
  }) async {
    final user = _user;
    if (user == null) {
      _errorMessage = 'Vui lòng đăng nhập để tạo phòng thay đồ chung.';
      notifyListeners();
      return null;
    }
    final validOutfits = outfits
        .where((o) => o.garments.isNotEmpty)
        .take(5)
        .toList(growable: false);
    if (validOutfits.isEmpty) {
      _errorMessage = 'Chưa có món đồ hợp lệ để đưa vào Phòng chung.';
      notifyListeners();
      return null;
    }
    if (_isBusy) return null;

    _isBusy = true;
    _errorMessage = null;
    _noticeMessage = null;
    notifyListeners();

    try {
      final room = await _repository.createRoomWithOutfits(
        host: user,
        title: title,
        outfits: validOutfits,
        allowGuestContribute: allowGuestContribute,
      );
      _clearActiveRoomLocalState();
      _enterRoom(room);
      _pendingOpenInviteSheet = openInviteOnEnter;
      unawaited(loadHostedRooms());
      return room;
    } on FittingRoomException catch (e) {
      _errorMessage = e.message;
      return null;
    } catch (_) {
      _errorMessage = 'Không thể mở Phòng thử đồ chung lúc này. Vui lòng thử lại.';
      return null;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  Future<bool> joinRoomByInput(String rawInput) async {
    final user = _user;
    if (user == null) {
      _errorMessage = 'Vui lòng đăng nhập để tham gia phòng.';
      notifyListeners();
      return false;
    }
    final code = FittingRoomCode.extract(rawInput);
    if (code == null) {
      _errorMessage = 'Mã phòng cần gồm 6 ký tự (hoặc dán link mời hợp lệ).';
      notifyListeners();
      return false;
    }
    if (_isBusy) return false;

    _isBusy = true;
    _errorMessage = null;
    _noticeMessage = null;
    notifyListeners();

    try {
      final room = await _repository.joinRoom(roomCode: code, user: user);
      _enterRoom(room);
      return true;
    } on FittingRoomException catch (e) {
      _errorMessage = e.message;
      return false;
    } catch (_) {
      _errorMessage = 'Không thể vào phòng lúc này. Vui lòng kiểm tra mạng và thử lại.';
      return false;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  Future<void> leaveActiveRoom() async {
    final room = _activeRoom;
    final uid = _user?.uid;
    _clearActiveRoomLocalState();
    _errorMessage = null;
    notifyListeners();

    if (room != null && uid != null && room.hostUid != uid) {
      try {
        await _repository.leaveRoom(roomCode: room.roomCode, uid: uid);
      } catch (_) {
        // Không chặn thoát màn hình nếu mất mạng.
      }
    }
    if (uid != null) {
      unawaited(loadHostedRooms());
    }
  }

  Future<bool> closeRoom(FittingRoom room) async {
    final uid = _user?.uid;
    if (uid == null || room.hostUid != uid) return false;
    _errorMessage = null;
    _noticeMessage = null;
    _closingBySelfCode = room.roomCode;

    try {
      await _repository.updateRoomSettings(
        roomCode: room.roomCode,
        status: 'closed',
      );
      await _cleanupRoomMedia(room);
      _hostedRooms = _hostedRooms
          .where((r) => r.roomCode != room.roomCode)
          .toList(growable: false);
      if (_activeRoom?.roomCode == room.roomCode) {
        await leaveActiveRoom();
      } else {
        unawaited(loadHostedRooms());
      }
      _noticeMessage =
          'Đã đóng phòng #${room.roomCode} và dọn ảnh thử đồ.';
      notifyListeners();
      return true;
    } catch (_) {
      _errorMessage = 'Không thể đóng phòng lúc này. Vui lòng thử lại.';
      notifyListeners();
      return false;
    } finally {
      _closingBySelfCode = null;
    }
  }

  Future<void> toggleGuestContribute(bool value) async {
    final room = _activeRoom;
    if (!isHost || room == null || !room.isOpen) return;
    _errorMessage = null;
    try {
      await _repository.updateRoomSettings(
        roomCode: room.roomCode,
        allowGuestContribute: value,
      );
    } catch (_) {
      _errorMessage = 'Không thể cập nhật quyền góp đồ. Vui lòng thử lại.';
      notifyListeners();
    }
  }

  void selectLook(String lookId) {
    if (_activeLookId == lookId) return;
    if (!looks.any((e) => e.id == lookId)) return;
    _activeLookId = lookId;
    _errorMessage = null;
    notifyListeners();
  }

  ({double x, double y}) _nextFreeFramePosition() {
    final currentLooks = looks;
    for (var slotIdx = 0; slotIdx < 16; slotIdx++) {
      final candidate = RoomOutfitLook.defaultFramePosition(slotIdx);
      final occupied = currentLooks.asMap().entries.any((entry) {
        final fallback = RoomOutfitLook.defaultFramePosition(entry.key);
        final existingX = entry.value.frameX ?? fallback.x;
        final existingY = entry.value.frameY ?? fallback.y;
        return (existingX - candidate.x).abs() < 120.0 &&
            (existingY - candidate.y).abs() < 120.0;
      });
      if (!occupied) return candidate;
    }
    return RoomOutfitLook.defaultFramePosition(currentLooks.length);
  }

  Future<bool> createLook({double? frameX, double? frameY}) async {
    final room = _activeRoom;
    final user = _user;
    if (room == null || user == null || !room.isOpen) return false;
    if (looks.length >= FittingRoom.maxLooks) {
      _errorMessage = 'Mỗi phòng tối đa ${FittingRoom.maxLooks} bộ phối.';
      notifyListeners();
      return false;
    }

    var nextNumber = looks.length + 1;
    final existingIds = looks.map((e) => e.id).toSet();
    while (existingIds.contains('look_$nextNumber')) {
      nextNumber++;
    }
    final lookId = 'look_$nextNumber';
    final title = 'Bộ #$nextNumber';
    final defaultPos = _nextFreeFramePosition();
    final safeX = (frameX ?? defaultPos.x).clamp(24.0, 1660.0);
    final safeY = (frameY ?? defaultPos.y).clamp(40.0, 920.0);
    _errorMessage = null;
    try {
      final created = await _repository.createLook(
        roomCode: room.roomCode,
        lookId: lookId,
        title: title,
        authorUid: user.uid,
        authorName: _displayName,
        frameX: safeX,
        frameY: safeY,
      );
      _activeLookId = created.id;
      notifyListeners();
      return true;
    } catch (e) {
      debugPrint('[FittingRoom] createLook error: $e');
      _errorMessage = 'Không thể tạo bộ phối mới. Vui lòng thử lại.';
      notifyListeners();
      return false;
    }
  }

  Future<void> moveLookFrame(String lookId, double frameX, double frameY) async {
    final room = _activeRoom;
    if (room == null || !room.isOpen) return;
    if (!looks.any((e) => e.id == lookId)) return;
    final safeX = frameX.clamp(24.0, 1660.0);
    final safeY = frameY.clamp(40.0, 920.0);
    _errorMessage = null;
    try {
      await _repository.updateLookPosition(
        roomCode: room.roomCode,
        lookId: lookId,
        frameX: safeX,
        frameY: safeY,
      );
    } catch (e) {
      debugPrint('[FittingRoom] moveLookFrame error: $e');
      _errorMessage = 'Không thể cập nhật vị trí khung bộ đồ.';
      notifyListeners();
    }
  }

  Future<void> deleteLook(String lookId) async {
    final room = _activeRoom;
    if (room == null) return;
    RoomOutfitLook? target;
    for (final look in looks) {
      if (look.id == lookId) {
        target = look;
        break;
      }
    }
    if (target == null || !canDeleteLook(target)) return;
    _errorMessage = null;
    try {
      await _repository.deleteLook(roomCode: room.roomCode, lookId: lookId);
      if (_activeLookId == lookId) {
        final remaining = looks.where((e) => e.id != lookId).toList(growable: false);
        _activeLookId = remaining.isNotEmpty ? remaining.first.id : null;
        notifyListeners();
      }
    } catch (_) {
      _errorMessage = 'Không thể xóa bộ phối lúc này.';
      notifyListeners();
    }
  }

  RoomGarmentSnapshot _withDefaultFrameSlot(
    RoomGarmentSnapshot item,
    List<RoomGarmentSnapshot> existing,
  ) {
    if (item.posX != null && item.posY != null) return item;
    final slot = RoomGarmentSnapshot.defaultFrameSlotFor(
      item.category,
      existing: existing,
    );
    return item.copyWith(
      posX: slot.posX,
      posY: slot.posY,
      scale: item.scale ?? slot.scale,
      zIndex: item.zIndex ?? slot.zIndex,
    );
  }

  Future<void> toggleOwnGarmentOnBoard(GarmentItem item) async {
    final room = _activeRoom;
    final look = activeLook;
    final user = _user;
    if (room == null || look == null || user == null) return;
    if (!room.isOpen) {
      _errorMessage = 'Phòng này đã đóng, không thể thay đổi bảng phối.';
      notifyListeners();
      return;
    }
    if (!canContributeFromOwnCloset) {
      _errorMessage = 'Chủ phòng hiện đang tắt quyền góp món mới từ tủ riêng.';
      notifyListeners();
      return;
    }

    final baseSnapshot = RoomGarmentSnapshot.fromGarmentItem(
      item,
      ownerUid: user.uid,
      ownerName: _displayName,
    );
    final snapshot = _withDefaultFrameSlot(baseSnapshot, look.items);

    final nextItems =
        TryOnService.applyOutfitSlotSelection<RoomGarmentSnapshot>(
          look.items,
          snapshot,
          idOf: (e) => e.entryId,
          categoryOf: (e) => e.category,
          maxItems: FittingRoom.maxBoardItems,
        );
    final wasRemoved =
        look.items.any((e) => e.entryId == snapshot.entryId) &&
        !nextItems.any((e) => e.entryId == snapshot.entryId);
    final alreadyOnRack = _rackItems.any((e) => e.entryId == snapshot.entryId);
    _errorMessage = null;
    try {
      await _repository.putItemOnLook(
        roomCode: room.roomCode,
        lookId: look.id,
        item: baseSnapshot,
        nextItems: nextItems,
        saveToRack: !wasRemoved && !alreadyOnRack,
      );
    } catch (e) {
      debugPrint('[FittingRoom] toggleOwnGarmentOnBoard error: $e');
      _errorMessage = 'Không thể đưa món đồ lên bộ phối. Vui lòng thử lại.';
      notifyListeners();
    }
  }

  Future<void> toggleRackItemOnBoard(RoomGarmentSnapshot item) async {
    final room = _activeRoom;
    final look = activeLook;
    if (room == null || look == null) return;
    if (!room.isOpen) {
      _errorMessage = 'Phòng này đã đóng, không thể thay đổi bảng phối.';
      notifyListeners();
      return;
    }

    final slotted = _withDefaultFrameSlot(item, look.items);
    final nextItems =
        TryOnService.applyOutfitSlotSelection<RoomGarmentSnapshot>(
          look.items,
          slotted,
          idOf: (e) => e.entryId,
          categoryOf: (e) => e.category,
          maxItems: FittingRoom.maxBoardItems,
        );

    _errorMessage = null;
    try {
      await _repository.updateLookItems(
        roomCode: room.roomCode,
        lookId: look.id,
        items: nextItems,
      );
    } catch (e) {
      debugPrint('[FittingRoom] toggleRackItemOnBoard error: $e');
      _errorMessage = 'Không thể cập nhật bộ phối. Vui lòng thử lại.';
      notifyListeners();
    }
  }

  Future<void> dropOwnGarmentOnCanvas(
    GarmentItem item, {
    String? targetLookId,
    required double x,
    required double y,
  }) async {
    final room = _activeRoom;
    final user = _user;
    if (room == null || user == null) return;
    if (!room.isOpen) {
      _errorMessage = 'Phòng này đã đóng, không thể thay đổi bảng phối.';
      notifyListeners();
      return;
    }
    if (!canContributeFromOwnCloset) {
      _errorMessage = 'Chủ phòng hiện đang tắt quyền góp món mới từ tủ riêng.';
      notifyListeners();
      return;
    }

    final snapshot = RoomGarmentSnapshot.fromGarmentItem(
      item,
      ownerUid: user.uid,
      ownerName: _displayName,
    );
    await _dropSnapshotOnCanvas(
      snapshot,
      targetLookId: targetLookId,
      x: x,
      y: y,
      saveToRackIfMissing: true,
    );
  }

  Future<void> dropRackItemOnCanvas(
    RoomGarmentSnapshot item, {
    String? targetLookId,
    required double x,
    required double y,
  }) async {
    final room = _activeRoom;
    if (room == null) return;
    if (!room.isOpen) {
      _errorMessage = 'Phòng này đã đóng, không thể thay đổi bảng phối.';
      notifyListeners();
      return;
    }
    await _dropSnapshotOnCanvas(
      item,
      targetLookId: targetLookId,
      x: x,
      y: y,
      saveToRackIfMissing: false,
    );
  }

  Future<void> _dropSnapshotOnCanvas(
    RoomGarmentSnapshot snapshot, {
    required String? targetLookId,
    required double x,
    required double y,
    required bool saveToRackIfMissing,
  }) async {
    final room = _activeRoom;
    if (room == null) return;
    final shouldSaveRack =
        saveToRackIfMissing && !_rackItems.any((e) => e.entryId == snapshot.entryId);

    if (targetLookId != null) {
      final targetLook = looks.where((e) => e.id == targetLookId).firstOrNull;
      if (targetLook == null) return;
      final existingIdx = targetLook.items.indexWhere((e) => e.entryId == snapshot.entryId);
      if (existingIdx == -1 && targetLook.items.length >= FittingRoom.maxBoardItems) {
        _errorMessage = 'Mỗi khung tối đa ${FittingRoom.maxBoardItems} món đồ.';
        notifyListeners();
        return;
      }
      final maxZ = targetLook.items.fold<int>(
        0,
        (acc, e) => (e.zIndex ?? 0) > acc ? (e.zIndex ?? 0) : acc,
      );
      final placed = snapshot.copyWith(
        posX: x.clamp(0.10, 0.90),
        posY: y.clamp(0.10, 0.90),
        scale: snapshot.scale ?? 1.0,
        zIndex: (maxZ + 1).clamp(1, 100),
      );
      final nextItems = existingIdx != -1
          ? [
              for (var i = 0; i < targetLook.items.length; i++)
                i == existingIdx ? placed : targetLook.items[i],
            ]
          : [...targetLook.items, placed];

      _errorMessage = null;
      _activeLookId = targetLook.id;
      try {
        await _repository.putItemOnLook(
          roomCode: room.roomCode,
          lookId: targetLook.id,
          item: snapshot,
          nextItems: nextItems,
          saveToRack: shouldSaveRack,
        );
      } catch (_) {
        _errorMessage = 'Không thể thả món đồ vào khung. Vui lòng thử lại.';
        notifyListeners();
      }
      return;
    }

    // Thả ra vùng nháp ngoài Khung.
    final currentScratchpad = scratchpadItems;
    final existingIdx = currentScratchpad.indexWhere((e) => e.entryId == snapshot.entryId);
    if (existingIdx == -1 && currentScratchpad.length >= FittingRoom.maxScratchpadItems) {
      _errorMessage = 'Vùng nháp tối đa ${FittingRoom.maxScratchpadItems} món đồ.';
      notifyListeners();
      return;
    }
    final maxZ = currentScratchpad.fold<int>(
      0,
      (acc, e) => (e.zIndex ?? 0) > acc ? (e.zIndex ?? 0) : acc,
    );
    final placed = snapshot.copyWith(
      posX: x.clamp(40.0, 1920.0),
      posY: y.clamp(40.0, 1320.0),
      scale: snapshot.scale ?? 1.0,
      zIndex: (maxZ + 1).clamp(1, 100),
    );
    final nextScratchpad = existingIdx != -1
        ? [
            for (var i = 0; i < currentScratchpad.length; i++)
              i == existingIdx ? placed : currentScratchpad[i],
          ]
        : [...currentScratchpad, placed];
    _errorMessage = null;
    try {
      await _repository.putItemOnBoard(
        roomCode: room.roomCode,
        item: snapshot,
        nextBoardItems: nextScratchpad,
        saveToRack: shouldSaveRack,
      );
    } catch (_) {
      _errorMessage = 'Không thể đặt món đồ lên vùng nháp.';
      notifyListeners();
    }
  }

  Future<void> updateStickerTransform({
    String? lookId,
    required String entryId,
    required double posX,
    required double posY,
    double? scale,
    int? zIndex,
  }) async {
    final room = _activeRoom;
    if (room == null || !room.isOpen) return;

    if (lookId != null) {
      final look = looks.where((e) => e.id == lookId).firstOrNull;
      if (look == null) return;
      final idx = look.items.indexWhere((e) => e.entryId == entryId);
      if (idx == -1) return;
      final current = look.items[idx];
      final updated = current.copyWith(
        posX: posX.clamp(0.08, 0.92),
        posY: posY.clamp(0.08, 0.92),
        scale: (scale ?? current.scale ?? 1.0).clamp(0.45, 1.85),
        zIndex: (zIndex ?? current.zIndex ?? (idx + 1)).clamp(0, 100),
      );
      final nextItems = [
        for (var i = 0; i < look.items.length; i++) i == idx ? updated : look.items[i],
      ];
      _errorMessage = null;
      try {
        await _repository.updateLookItems(
          roomCode: room.roomCode,
          lookId: look.id,
          items: nextItems,
        );
      } catch (_) {
        _errorMessage = 'Không thể lưu vị trí món đồ.';
        notifyListeners();
      }
      return;
    }

    final currentScratchpad = scratchpadItems;
    final idx = currentScratchpad.indexWhere((e) => e.entryId == entryId);
    if (idx == -1) return;
    final current = currentScratchpad[idx];
    final updated = current.copyWith(
      posX: posX.clamp(40.0, 1920.0),
      posY: posY.clamp(40.0, 1320.0),
      scale: (scale ?? current.scale ?? 1.0).clamp(0.45, 1.85),
      zIndex: (zIndex ?? current.zIndex ?? (idx + 1)).clamp(0, 100),
    );
    final nextBoard = [
      for (var i = 0; i < currentScratchpad.length; i++)
        i == idx ? updated : currentScratchpad[i],
    ];
    _errorMessage = null;
    try {
      await _repository.updateBoardItems(
        roomCode: room.roomCode,
        boardItems: nextBoard,
      );
    } catch (_) {
      _errorMessage = 'Không thể lưu vị trí món đồ trên vùng nháp.';
      notifyListeners();
    }
  }

  Future<void> bringStickerToFront({
    String? lookId,
    required String entryId,
  }) async {
    final list = lookId != null
        ? (looks.where((e) => e.id == lookId).firstOrNull?.items ?? const [])
        : scratchpadItems;
    final current = list.where((e) => e.entryId == entryId).firstOrNull;
    if (current == null) return;
    final maxZ = list.fold<int>(
      0,
      (acc, e) => (e.zIndex ?? 0) > acc ? (e.zIndex ?? 0) : acc,
    );
    final nextZ = (maxZ + 1).clamp(1, 100);
    await updateStickerTransform(
      lookId: lookId,
      entryId: entryId,
      posX: current.posX ?? (lookId != null ? 0.5 : 200.0),
      posY: current.posY ?? (lookId != null ? 0.5 : 200.0),
      scale: current.scale,
      zIndex: nextZ,
    );
  }

  Future<void> moveStickerAcrossContainers({
    required String entryId,
    String? fromLookId,
    String? toLookId,
    required double destX,
    required double destY,
  }) async {
    final room = _activeRoom;
    if (room == null || !room.isOpen) return;
    if (fromLookId == toLookId) {
      await updateStickerTransform(
        lookId: toLookId,
        entryId: entryId,
        posX: destX,
        posY: destY,
      );
      return;
    }

    final sourceList = fromLookId != null
        ? (looks.where((e) => e.id == fromLookId).firstOrNull?.items ?? const [])
        : scratchpadItems;
    final moving = sourceList.where((e) => e.entryId == entryId).firstOrNull;
    if (moving == null) return;

    final nextSource = sourceList
        .where((e) => e.entryId != entryId)
        .toList(growable: false);

    if (toLookId != null) {
      final targetLook = looks.where((e) => e.id == toLookId).firstOrNull;
      if (targetLook == null) return;
      final alreadyInTarget = targetLook.items.any((e) => e.entryId == entryId);
      if (!alreadyInTarget && targetLook.items.length >= FittingRoom.maxBoardItems) {
        _errorMessage = 'Mỗi khung tối đa ${FittingRoom.maxBoardItems} món đồ.';
        notifyListeners();
        return;
      }
      final maxZ = targetLook.items.fold<int>(
        0,
        (acc, e) => (e.zIndex ?? 0) > acc ? (e.zIndex ?? 0) : acc,
      );
      final placed = moving.copyWith(
        posX: destX.clamp(0.08, 0.92),
        posY: destY.clamp(0.08, 0.92),
        scale: moving.scale ?? 1.0,
        zIndex: (maxZ + 1).clamp(1, 100),
      );
      final nextTarget = alreadyInTarget
          ? [for (final e in targetLook.items) e.entryId == entryId ? placed : e]
          : [...targetLook.items, placed];

      _errorMessage = null;
      _activeLookId = targetLook.id;
      try {
        await _repository.transferItemBetweenLookAndScratchpad(
          roomCode: room.roomCode,
          sourceLookId: fromLookId,
          nextSourceLookItems: fromLookId != null ? nextSource : null,
          targetLookId: toLookId,
          nextTargetLookItems: nextTarget,
          nextBoardItems: fromLookId == null ? nextSource : null,
        );
      } catch (_) {
        _errorMessage = 'Không thể chuyển món đồ sang khung.';
        notifyListeners();
      }
      return;
    }

    // Moving from a Frame to the scratchpad.
    final currentScratchpad = scratchpadItems;
    final alreadyOnScratch = currentScratchpad.any((e) => e.entryId == entryId);
    if (!alreadyOnScratch &&
        currentScratchpad.length >= FittingRoom.maxScratchpadItems) {
      _errorMessage = 'Vùng nháp tối đa ${FittingRoom.maxScratchpadItems} món đồ.';
      notifyListeners();
      return;
    }
    final maxZ = currentScratchpad.fold<int>(
      0,
      (acc, e) => (e.zIndex ?? 0) > acc ? (e.zIndex ?? 0) : acc,
    );
    final placed = moving.copyWith(
      posX: destX.clamp(40.0, 1920.0),
      posY: destY.clamp(40.0, 1320.0),
      scale: moving.scale ?? 1.0,
      zIndex: (maxZ + 1).clamp(1, 100),
    );
    final nextScratchpad = alreadyOnScratch
        ? [for (final e in currentScratchpad) e.entryId == entryId ? placed : e]
        : [...currentScratchpad, placed];
    _errorMessage = null;
    try {
      await _repository.transferItemBetweenLookAndScratchpad(
        roomCode: room.roomCode,
        sourceLookId: fromLookId,
        nextSourceLookItems: fromLookId != null ? nextSource : null,
        nextBoardItems: nextScratchpad,
      );
    } catch (_) {
      _errorMessage = 'Không thể đưa món đồ ra vùng nháp.';
      notifyListeners();
    }
  }

  Future<void> removeScratchpadItem(String entryId) async {
    final room = _activeRoom;
    if (room == null || !room.isOpen) return;
    final next = scratchpadItems
        .where((e) => e.entryId != entryId)
        .toList(growable: false);
    if (next.length == scratchpadItems.length) return;
    _errorMessage = null;
    try {
      await _repository.updateBoardItems(
        roomCode: room.roomCode,
        boardItems: next,
      );
    } catch (_) {
      _errorMessage = 'Không thể gỡ món khỏi vùng nháp.';
      notifyListeners();
    }
  }

  Future<void> removeBoardItem(String entryId, {String? lookId}) async {
    final room = _activeRoom;
    if (room == null || !room.isOpen) return;
    final targetLook = lookId == null
        ? activeLook
        : looks.where((e) => e.id == lookId).firstOrNull;
    if (targetLook == null) return;

    final next = targetLook.items
        .where((e) => e.entryId != entryId)
        .toList(growable: false);
    if (next.length == targetLook.items.length) return;
    _errorMessage = null;
    try {
      await _repository.updateLookItems(
        roomCode: room.roomCode,
        lookId: targetLook.id,
        items: next,
      );
    } catch (_) {
      _errorMessage = 'Không thể gỡ món khỏi bộ phối.';
      notifyListeners();
    }
  }

  Future<void> toggleReaction(String reaction, {String? lookId}) async {
    final room = _activeRoom;
    final user = _user;
    if (room == null || user == null || !room.isOpen) return;
    if (reaction != 'heart' && reaction != 'fire') return;

    final targetLook = lookId == null
        ? activeLook
        : looks.where((e) => e.id == lookId).firstOrNull;
    if (targetLook == null) return;

    final currentReaction = myReactionForLook(targetLook);
    final nextVote = currentReaction == reaction
        ? null
        : RoomVote(
            lookId: targetLook.id,
            uid: user.uid,
            displayName: _displayName,
            reaction: reaction,
            boardSignature: targetLook.signature,
            updatedAt: DateTime.now(),
          );
    _errorMessage = null;
    try {
      await _repository.setVote(
        roomCode: room.roomCode,
        lookId: targetLook.id,
        uid: user.uid,
        vote: nextVote,
      );
    } catch (_) {
      _errorMessage = 'Không thể gửi bình chọn lúc này.';
      notifyListeners();
    }
  }

  Future<bool> sendComment(String rawText, {String? lookId}) async {
    final room = _activeRoom;
    final user = _user;
    if (room == null || user == null || !room.isOpen) return false;
    final trimmed = rawText.trim();
    if (trimmed.isEmpty) return false;
    final safeText = trimmed.length > 200 ? trimmed.substring(0, 200) : trimmed;

    _errorMessage = null;
    try {
      await _repository.addComment(
        roomCode: room.roomCode,
        authorUid: user.uid,
        authorName: _displayName,
        text: safeText,
        lookId: lookId,
      );
      return true;
    } catch (_) {
      _errorMessage = 'Không thể gửi góp ý lúc này.';
      notifyListeners();
      return false;
    }
  }

  /// Creates an isolated [TryOnViewModel] pre-seeded with a Frame's garments.
  TryOnViewModel createRoomTryOnViewModel(RoomOutfitLook look) {
    final vm = TryOnViewModel(
      tryOnService: _tryOnService,
      imageLoader: _imageLoader,
      photoPicker: _photoPicker,
      gallerySaver: _gallerySaver,
    )..bindUser(_user?.uid);
    vm.seedRoomOutfit(
      look.items.map((e) => e.toTempGarmentItem()).toList(growable: false),
    );
    return vm;
  }

  /// Uploads and projects a Try-On result from fullscreen Try-On onto a room Frame (host only).
  Future<bool> publishTryOnResultToLook({
    required String lookId,
    required List<GarmentItem> garments,
    required TryOnPersonMode personMode,
    required TryOnModelPreset selectedModel,
    required Uint8List beforeBytes,
    required Uint8List resultBytes,
    required bool shareConsentConfirmed,
  }) async {
    final room = _activeRoom;
    final user = _user;
    if (room == null || user == null || !isHost) {
      _errorMessage = 'Chỉ chủ phòng mới có quyền chiếu ảnh AI lên phòng chung.';
      notifyListeners();
      return false;
    }
    if (!room.isOpen) {
      _errorMessage = 'Phòng đã đóng.';
      notifyListeners();
      return false;
    }
    if (personMode == TryOnPersonMode.personalPhoto && !shareConsentConfirmed) {
      _errorMessage = 'Vui lòng đồng ý chia sẻ ảnh thử đồ vào phòng chung.';
      notifyListeners();
      return false;
    }

    try {
      final detected = TryOnService.detectImageMediaType(resultBytes);
      final mediaType = detected ?? MediaType('image', 'png');
      final ext = mediaType.subtype == 'jpeg' ? 'jpg' : mediaType.subtype;
      final uploaded = await _mediaUploadService.uploadTryOnResult(
        bytes: resultBytes,
        filename: 'room_tryon.$ext',
        contentType: mediaType,
      );

      final ids = garments.map((e) => e.id).toList()..sort();
      final personKey = personMode == TryOnPersonMode.standardModel
          ? 'model:${selectedModel.id}'
          : 'personal:${beforeBytes.length}';
      final rawKey = '$personKey|${ids.join(",")}|flat-lay';
      final cacheKey = rawKey.length <= 200 ? rawKey : rawKey.substring(0, 200);

      final joinedIds = ids.join(',');
      final summaryIds =
          joinedIds.length > 290 ? joinedIds.substring(0, 290) : joinedIds;
      final joinedNames = garments.map((e) => e.name).join(' + ');
      final summaryNames = joinedNames.length > 150
          ? '${joinedNames.substring(0, 147)}...'
          : joinedNames;

      final roomResult = RoomTryOnResult(
        cacheKey: cacheKey,
        garmentEntryId: summaryIds.isEmpty ? lookId : summaryIds,
        garmentName: summaryNames.isEmpty ? 'Bộ phối' : summaryNames,
        personMode: personMode.name,
        modelPresetId:
            personMode == TryOnPersonMode.standardModel ? selectedModel.id : null,
        resultImageUrl: uploaded.secureUrl,
        resultPublicId: uploaded.publicId,
        createdByUid: user.uid,
        createdAt: DateTime.now(),
      );

      final nextCache = [
        roomResult,
        ...room.tryOnCache.where((e) => e.cacheKey != cacheKey),
      ];
      final keptCache =
          nextCache.take(FittingRoom.maxTryOnCache).toList(growable: false);
      for (final old in nextCache.skip(FittingRoom.maxTryOnCache)) {
        if (old.resultPublicId != null) {
          unawaited(_safeDeleteMedia(old.resultPublicId!));
        }
      }

      await _repository.publishLookTryOnResult(
        roomCode: room.roomCode,
        lookId: lookId,
        preview: roomResult,
        cache: keptCache,
      );

      _lastBeforeBytes = beforeBytes;
      _lastResultBytes = resultBytes;
      _lastResultKey = cacheKey;
      _tryOnStage = TryOnProgressStage.completed;
      _errorMessage = null;
      notifyListeners();
      return true;
    } on ClosetApiException catch (e) {
      _errorMessage = e.message;
      notifyListeners();
      return false;
    } catch (_) {
      _errorMessage = 'Không thể chiếu ảnh AI lên khung bộ đồ lúc này.';
      notifyListeners();
      return false;
    }
  }

  // --- Layer 2 Try-On controls ---

  void setTryOnMode(TryOnPersonMode mode) {
    if (_tryOnMode == mode) return;
    _tryOnMode = mode;
    _errorMessage = null;
    notifyListeners();
  }

  void selectTryOnModel(TryOnModelPreset preset) {
    _selectedModel = preset;
    _tryOnMode = TryOnPersonMode.standardModel;
    _errorMessage = null;
    notifyListeners();
  }

  Future<void> pickPersonalPhoto(PhotoSource source) async {
    _errorMessage = null;
    try {
      final picked = await _photoPicker.pick(source);
      if (picked == null) return;
      if (picked.bytes.length > TryOnService.maxImageBytes) {
        _errorMessage = 'Ảnh cá nhân vượt giới hạn 8 MB. Hãy chọn ảnh nhẹ hơn.';
        notifyListeners();
        return;
      }
      final detected = TryOnService.detectImageMediaType(picked.bytes);
      if (detected == null) {
        _errorMessage = 'Ảnh cần là JPEG, PNG hoặc WebP.';
        notifyListeners();
        return;
      }
      _tryOnMode = TryOnPersonMode.personalPhoto;
      _personalPhoto = PickedPhoto(
        path: picked.path,
        bytes: picked.bytes,
        filename: picked.filename,
        contentType: detected,
      );
      // Bắt buộc reset cả 2 consent mỗi khi đổi ảnh cá nhân mới.
      _consentAiTemp = false;
      _consentShareToRoom = false;
      notifyListeners();
    } catch (_) {
      _errorMessage = 'Không thể mở ảnh từ thiết bị. Vui lòng thử lại.';
      notifyListeners();
    }
  }

  void clearPersonalPhoto() {
    _personalPhoto = null;
    _consentAiTemp = false;
    _consentShareToRoom = false;
    notifyListeners();
  }

  void setConsentAiTemp(bool value) {
    if (_consentAiTemp == value) return;
    _consentAiTemp = value;
    _errorMessage = null;
    notifyListeners();
  }

  void setConsentShareToRoom(bool value) {
    if (_consentShareToRoom == value) return;
    _consentShareToRoom = value;
    _errorMessage = null;
    notifyListeners();
  }

  void resetSheetConsentsIfPersonal() {
    if (_consentAiTemp || _consentShareToRoom) {
      _consentAiTemp = false;
      _consentShareToRoom = false;
      notifyListeners();
    }
  }

  void cancelSharedTryOn() {
    if (!isTryOnRunning) return;
    _tryOnSeq++;
    _tryOnStage = TryOnProgressStage.idle;
    _errorMessage = null;
    notifyListeners();
  }

  Future<bool> runSharedTryOn(List<String> garmentEntryIds) async {
    final room = _activeRoom;
    final look = activeLook;
    final user = _user;
    if (room == null || look == null || user == null || !isHost) {
      _errorMessage = 'Chỉ chủ phòng mới có quyền chạy Thử đồ AI chung.';
      notifyListeners();
      return false;
    }
    if (!room.isOpen) {
      _errorMessage = 'Phòng đã đóng.';
      notifyListeners();
      return false;
    }

    final selected = <RoomGarmentSnapshot>[];
    for (final entryId in garmentEntryIds.take(4)) {
      for (final item in look.items) {
        if (item.entryId == entryId &&
            TryOnService.mapOutfitCategory(item.category) != null) {
          selected.add(item);
          break;
        }
      }
    }
    if (selected.isEmpty) {
      _errorMessage = 'Hãy đặt món đồ hợp lệ lên bộ phối trước khi thử AI.';
      notifyListeners();
      return false;
    }

    if (_tryOnMode == TryOnPersonMode.personalPhoto) {
      if (_personalPhoto == null) {
        _errorMessage = 'Hãy chọn ảnh của bạn trước khi mặc thử.';
        notifyListeners();
        return false;
      }
      if (!_consentAiTemp || !_consentShareToRoom) {
        _errorMessage =
            'Vui lòng xác nhận đủ cả 2 mục đồng ý trước khi thử đồ chung.';
        notifyListeners();
        return false;
      }
    }

    if (isTryOnRunning) return false;

    final cacheKey = _buildRoomCacheKey(
      selected.map((e) => e.entryId).toList(growable: false),
    );
    for (final cached in room.tryOnCache) {
      if (cached.cacheKey == cacheKey) {
        _errorMessage = null;
        _tryOnFromCache = true;
        _tryOnStage = TryOnProgressStage.completed;
        try {
          await _repository.publishLookTryOnResult(
            roomCode: room.roomCode,
            lookId: look.id,
            preview: cached,
            cache: room.tryOnCache,
          );
          return true;
        } catch (_) {
          _tryOnStage = TryOnProgressStage.idle;
          _errorMessage = 'Không thể cập nhật kết quả thử đồ từ bộ nhớ đệm.';
          notifyListeners();
          return false;
        }
      }
    }

    final seq = ++_tryOnSeq;
    _errorMessage = null;
    _tryOnFromCache = false;
    _tryOnStage = TryOnProgressStage.preparingImages;
    notifyListeners();

    try {
      final personLoaded = await _loadPersonBytes();
      if (seq != _tryOnSeq) return false;

      final loadedGarments = <LoadedImageBytes>[];
      for (final item in selected) {
        loadedGarments.add(
          await _imageLoader.loadGarment(item.toTempGarmentItem()),
        );
        if (seq != _tryOnSeq) return false;
      }

      _tryOnStage = TryOnProgressStage.processingGpu;
      notifyListeners();

      final single = selected.length == 1 ? selected.first : null;
      final singleBasicCat = single != null && single.category != 'outerwear'
          ? TryOnService.mapGarmentCategory(single.category)
          : null;

      final TryOnRunResult result;
      if (singleBasicCat != null) {
        result = await _tryOnService.tryOn(
          personImage: personLoaded,
          garmentImage: loadedGarments.first,
          category: singleBasicCat,
          garmentPhotoType: 'flat-lay',
        );
      } else {
        final outfitItems = [
          for (var i = 0; i < selected.length; i++)
            OutfitTryOnItem(
              image: loadedGarments[i],
              category: TryOnService.mapOutfitCategory(selected[i].category)!,
              garmentPhotoType: 'flat-lay',
            ),
        ];
        result = await _tryOnService.tryOnOutfit(
          personImage: personLoaded,
          items: outfitItems,
        );
      }
      if (seq != _tryOnSeq) return false;

      final mediaType = _resolveResultMediaType(result);
      final ext = mediaType.subtype == 'jpeg' ? 'jpg' : mediaType.subtype;
      final uploaded = await _mediaUploadService.uploadTryOnResult(
        bytes: result.imageBytes,
        filename: 'room_tryon.$ext',
        contentType: mediaType,
      );
      if (seq != _tryOnSeq) {
        unawaited(_safeDeleteMedia(uploaded.publicId));
        return false;
      }

      final joinedEntryIds = selected.map((e) => e.entryId).join(',');
      final summaryEntryIds = joinedEntryIds.length > 290
          ? joinedEntryIds.substring(0, 290)
          : joinedEntryIds;
      final joinedNames = selected.map((e) => e.name).join(' + ');
      final summaryNames = joinedNames.length > 150
          ? '${joinedNames.substring(0, 147)}...'
          : joinedNames;

      final roomResult = RoomTryOnResult(
        cacheKey: cacheKey,
        garmentEntryId: summaryEntryIds,
        garmentName: summaryNames,
        personMode: _tryOnMode.name,
        modelPresetId: _tryOnMode == TryOnPersonMode.standardModel
            ? _selectedModel.id
            : null,
        resultImageUrl: uploaded.secureUrl,
        resultPublicId: uploaded.publicId,
        createdByUid: user.uid,
        createdAt: DateTime.now(),
      );

      final nextCache = [
        roomResult,
        ...room.tryOnCache.where((e) => e.cacheKey != cacheKey),
      ];
      final keptCache = nextCache.take(FittingRoom.maxTryOnCache).toList(growable: false);
      final evicted = nextCache.skip(FittingRoom.maxTryOnCache);
      for (final old in evicted) {
        if (old.resultPublicId != null) {
          unawaited(_safeDeleteMedia(old.resultPublicId!));
        }
      }

      await _repository.publishLookTryOnResult(
        roomCode: room.roomCode,
        lookId: look.id,
        preview: roomResult,
        cache: keptCache,
      );
      if (seq != _tryOnSeq) return false;

      _lastBeforeBytes = personLoaded.bytes;
      _lastResultBytes = result.imageBytes;
      _lastResultKey = cacheKey;
      _tryOnStage = TryOnProgressStage.completed;
      notifyListeners();
      return true;
    } on ClosetApiException catch (e) {
      if (seq != _tryOnSeq) return false;
      _tryOnStage = TryOnProgressStage.idle;
      _errorMessage = e.message;
      notifyListeners();
      return false;
    } catch (_) {
      if (seq != _tryOnSeq) return false;
      _tryOnStage = TryOnProgressStage.idle;
      _errorMessage = 'Không thể thử đồ AI cho phòng lúc này. Vui lòng thử lại.';
      notifyListeners();
      return false;
    }
  }

  Future<void> clearSharedTryOnPreview({String? lookId}) async {
    final room = _activeRoom;
    final targetLook = lookId == null
        ? activeLook
        : looks.where((e) => e.id == lookId).firstOrNull;
    final preview = targetLook?.tryOnPreview;
    if (!isHost || room == null || targetLook == null || preview == null) return;
    final remainingCache = room.tryOnCache
        .where((e) => e.cacheKey != preview.cacheKey)
        .toList(growable: false);
    try {
      await _repository.publishLookTryOnResult(
        roomCode: room.roomCode,
        lookId: targetLook.id,
        preview: null,
        cache: remainingCache,
      );
      if (preview.resultPublicId != null) {
        unawaited(_safeDeleteMedia(preview.resultPublicId!));
      }
      _lastBeforeBytes = null;
      _lastResultBytes = null;
      _lastResultKey = null;
      _tryOnStage = TryOnProgressStage.idle;
      notifyListeners();
    } catch (_) {
      _errorMessage = 'Không thể xóa ảnh thử đồ khỏi phòng.';
      notifyListeners();
    }
  }

  void _enterRoom(FittingRoom room) {
    _cancelSubscriptions();
    _activeRoom = room;
    _resetTryOnState();

    final code = room.roomCode;
    _roomSub = _repository.watchRoom(code).listen(
      (updated) {
        if (updated == null) {
          _clearActiveRoomLocalState();
          _errorMessage = null;
          _noticeMessage = 'Phòng thay đồ này không còn tồn tại.';
          if (_user != null) {
            unawaited(loadHostedRooms());
          }
        } else if (!updated.isOpen) {
          if (_closingBySelfCode == updated.roomCode) return;
          _clearActiveRoomLocalState();
          _hostedRooms = _hostedRooms
              .where((r) => r.roomCode != updated.roomCode)
              .toList(growable: false);
          _errorMessage = null;
          _noticeMessage = 'Phòng #${updated.roomCode} đã được chủ phòng đóng.';
          if (_user != null) {
            unawaited(loadHostedRooms());
          }
        } else {
          _activeRoom = updated;
        }
        notifyListeners();
      },
      onError: _handleRealtimeError,
    );
    _membersSub = _repository.watchMembers(code).listen(
      (data) {
        _members = data;
        notifyListeners();
      },
      onError: _handleRealtimeError,
    );
    _rackSub = _repository.watchRackItems(code).listen(
      (data) {
        _rackItems = data;
        notifyListeners();
      },
      onError: _handleRealtimeError,
    );
    _looksSub = _repository.watchLooks(code).listen(
      (data) {
        _looks = data;
        if (_looks.isNotEmpty &&
            (_activeLookId == null ||
                !_looks.any((e) => e.id == _activeLookId))) {
          _activeLookId = _looks.first.id;
        }
        notifyListeners();
      },
      onError: _handleRealtimeError,
    );
    _votesSub = _repository.watchVotes(code).listen(
      (data) {
        _votes = data;
        notifyListeners();
      },
      onError: _handleRealtimeError,
    );
    _commentsSub = _repository.watchComments(code).listen(
      (data) {
        _comments = data;
        notifyListeners();
      },
      onError: _handleRealtimeError,
    );
  }

  void _handleRealtimeError(Object error, StackTrace stackTrace) {
    if (_user == null || _activeRoom == null) return;
    const message =
        'Kết nối phòng thay đồ bị gián đoạn. Vui lòng kiểm tra mạng hoặc mở lại phòng.';
    if (_errorMessage == message) return;
    _errorMessage = message;
    notifyListeners();
  }

  void _cancelSubscriptions() {
    unawaited(detachRealtime());
  }

  void _resetTryOnState() {
    _tryOnMode = TryOnPersonMode.standardModel;
    _selectedModel = kStandardTryOnModels.first;
    _personalPhoto = null;
    _consentAiTemp = false;
    _consentShareToRoom = false;
    _tryOnStage = TryOnProgressStage.idle;
    _tryOnFromCache = false;
    _lastBeforeBytes = null;
    _lastResultBytes = null;
    _lastResultKey = null;
  }

  Future<LoadedImageBytes> _loadPersonBytes() async {
    if (_tryOnMode == TryOnPersonMode.standardModel) {
      return _imageLoader.loadAsset(_selectedModel.assetPath);
    }
    final photo = _personalPhoto!;
    return LoadedImageBytes(
      bytes: photo.bytes,
      filename: photo.filename,
      contentType: photo.contentType,
    );
  }

  String _buildRoomCacheKey(List<String> garmentEntryIds) {
    final personKey = _tryOnMode == TryOnPersonMode.standardModel
        ? 'model:${_selectedModel.id}'
        : 'personal:${_personalPhoto?.path}:${_personalPhoto?.bytes.length}';
    final sorted = [...garmentEntryIds]..sort();
    final key = '$personKey|${sorted.join(",")}|flat-lay';
    return key.length <= 200 ? key : key.substring(0, 200);
  }

  MediaType _resolveResultMediaType(TryOnRunResult result) {
    final detected = TryOnService.detectImageMediaType(result.imageBytes);
    if (detected != null) return detected;
    if (result.contentType.contains('jpeg') || result.contentType.contains('jpg')) {
      return MediaType('image', 'jpeg');
    }
    if (result.contentType.contains('webp')) {
      return MediaType('image', 'webp');
    }
    return MediaType('image', 'png');
  }

  Future<void> _cleanupRoomMedia(FittingRoom room) async {
    final ids = <String>{
      if (room.tryOnPreview?.resultPublicId != null)
        room.tryOnPreview!.resultPublicId!,
      for (final item in room.tryOnCache)
        if (item.resultPublicId != null) item.resultPublicId!,
      for (final look in _looks)
        if (look.tryOnPreview?.resultPublicId != null)
          look.tryOnPreview!.resultPublicId!,
    };
    for (final publicId in ids) {
      await _safeDeleteMedia(publicId);
    }
  }

  Future<void> _safeDeleteMedia(String publicId) async {
    try {
      await _mediaUploadService.deleteMedia(publicId);
    } catch (_) {
      // Best-effort cleanup; never block room lifecycle.
    }
  }

  @override
  void dispose() {
    _tryOnSeq++;
    _cancelSubscriptions();
    super.dispose();
  }
}
