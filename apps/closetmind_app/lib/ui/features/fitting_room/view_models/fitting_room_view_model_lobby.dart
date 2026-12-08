part of 'fitting_room_view_model.dart';

extension FittingRoomViewModelLobby on FittingRoomViewModel {
  Future<void> loadHostedRooms() async {
    final uid = _user?.uid;
    if (uid == null || _isLoadingLobby) return;
    _isLoadingLobby = true;
    _notify();
    try {
      _hostedRooms = await _repository.loadHostedOpenRooms(uid);
    } catch (_) {
      // Giữ im lặng khi tải danh sách phòng nền để không chặn người dùng nhập mã.
    } finally {
      _isLoadingLobby = false;
      _notify();
    }
  }

  Future<bool> createRoom({
    required String title,
    bool allowGuestContribute = true,
  }) async {
    final user = _user;
    if (user == null) {
      _errorMessage = 'Vui lòng đăng nhập để tạo phòng thay đồ chung.';
      _notify();
      return false;
    }
    if (_isBusy) return false;

    _isBusy = true;
    _errorMessage = null;
    _noticeMessage = null;
    _notify();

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
      _notify();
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
      _notify();
      return null;
    }
    final validOutfits = outfits
        .where((o) => o.garments.isNotEmpty)
        .take(5)
        .toList(growable: false);
    if (validOutfits.isEmpty) {
      _errorMessage = 'Chưa có món đồ hợp lệ để đưa vào Phòng chung.';
      _notify();
      return null;
    }
    if (_isBusy) return null;

    _isBusy = true;
    _errorMessage = null;
    _noticeMessage = null;
    _notify();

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
      _notify();
    }
  }

  Future<bool> joinRoomByInput(String rawInput) async {
    final user = _user;
    if (user == null) {
      _errorMessage = 'Vui lòng đăng nhập để tham gia phòng.';
      _notify();
      return false;
    }
    final code = FittingRoomCode.extract(rawInput);
    if (code == null) {
      _errorMessage = 'Mã phòng cần gồm 6 ký tự (hoặc dán link mời hợp lệ).';
      _notify();
      return false;
    }
    if (_isBusy) return false;

    _isBusy = true;
    _errorMessage = null;
    _noticeMessage = null;
    _notify();

    try {
      final room = await _repository.joinRoom(roomCode: code, user: user);
      _enterRoom(room);
      return true;
    } on FittingRoomException catch (e) {
      _errorMessage = e.message;
      return false;
    } catch (_) {
      _errorMessage =
          'Không thể vào phòng lúc này. Vui lòng kiểm tra mạng và thử lại.';
      return false;
    } finally {
      _isBusy = false;
      _notify();
    }
  }

  Future<void> leaveActiveRoom() async {
    final room = _activeRoom;
    final uid = _user?.uid;
    _clearActiveRoomLocalState();
    _errorMessage = null;
    _notify();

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
      _notify();
      return true;
    } catch (_) {
      _errorMessage = 'Không thể đóng phòng lúc này. Vui lòng thử lại.';
      _notify();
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
      _notify();
    }
  }

  void selectLook(String lookId) {
    if (_activeLookId == lookId) return;
    if (!looks.any((e) => e.id == lookId)) return;
    _activeLookId = lookId;
    _errorMessage = null;
    _notify();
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
      _notify();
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
      _notify();
      return true;
    } catch (e) {
      debugPrint('[FittingRoom] createLook error: $e');
      _errorMessage = 'Không thể tạo bộ phối mới. Vui lòng thử lại.';
      _notify();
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
      _notify();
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
        final remaining =
            looks.where((e) => e.id != lookId).toList(growable: false);
        _activeLookId = remaining.isNotEmpty ? remaining.first.id : null;
        _notify();
      }
    } catch (_) {
      _errorMessage = 'Không thể xóa bộ phối lúc này.';
      _notify();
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
      _notify();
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
      _notify();
      return false;
    }
  }
}
