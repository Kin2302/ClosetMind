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

part 'fitting_room_view_model_board.dart';
part 'fitting_room_view_model_lobby.dart';
part 'fitting_room_view_model_tryon.dart';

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

  StreamSubscription<List<FittingRoom>>? _hostedRoomsSub;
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
      .where((e) => TryOnService.mapGarmentCategory(e.category) != null)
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

  void _notify() => notifyListeners();

  Future<void> detachRealtime() async {
    final hostedSub = _hostedRoomsSub;
    _hostedRoomsSub = null;
    await hostedSub?.cancel();
    await _cancelActiveRoomSubscriptions();
  }

  Future<void> _cancelActiveRoomSubscriptions() async {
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

  void _startHostedRoomsWatch(String uid) {
    if (_hostedRoomsSub != null) return;
    _isLoadingLobby = true;
    try {
      _hostedRoomsSub = _repository.watchHostedOpenRooms(uid).listen(
        (rooms) {
          if (_user?.uid != uid) return;
          _hostedRooms = rooms;
          _isLoadingLobby = false;
          notifyListeners();
        },
        onError: (_) {
          if (_user?.uid != uid) return;
          _isLoadingLobby = false;
          notifyListeners();
        },
      );
    } catch (_) {
      _isLoadingLobby = false;
    }
  }

  void bindUser(AppUser? user) {
    if (_user?.uid == user?.uid) {
      _user = user;
      if (user != null) {
        if (_hostedRoomsSub == null) {
          _startHostedRoomsWatch(user.uid);
        }
        if (_activeRoom != null && _roomSub == null) {
          _enterRoom(_activeRoom!);
        }
      }
      return;
    }
    _user = user;
    _tryOnSeq++;
    unawaited(detachRealtime());
    _activeRoom = null;
    _hostedRooms = const [];
    _isLoadingLobby = false;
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
    if (user != null) {
      _startHostedRoomsWatch(user.uid);
    }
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
    unawaited(_cancelActiveRoomSubscriptions());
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
    unawaited(detachRealtime());
    super.dispose();
  }
}
