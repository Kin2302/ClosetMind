part of 'fitting_room_view_model.dart';

extension FittingRoomViewModelBoard on FittingRoomViewModel {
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
      _notify();
      return;
    }
    if (!canContributeFromOwnCloset) {
      _errorMessage = 'Chủ phòng hiện đang tắt quyền góp món mới từ tủ riêng.';
      _notify();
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
      _notify();
    }
  }

  Future<void> toggleRackItemOnBoard(RoomGarmentSnapshot item) async {
    final room = _activeRoom;
    final look = activeLook;
    if (room == null || look == null) return;
    if (!room.isOpen) {
      _errorMessage = 'Phòng này đã đóng, không thể thay đổi bảng phối.';
      _notify();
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
      _notify();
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
      _notify();
      return;
    }
    if (!canContributeFromOwnCloset) {
      _errorMessage = 'Chủ phòng hiện đang tắt quyền góp món mới từ tủ riêng.';
      _notify();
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
      _notify();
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
        saveToRackIfMissing &&
        !_rackItems.any((e) => e.entryId == snapshot.entryId);

    if (targetLookId != null) {
      final targetLook = looks.where((e) => e.id == targetLookId).firstOrNull;
      if (targetLook == null) return;
      final existingIdx =
          targetLook.items.indexWhere((e) => e.entryId == snapshot.entryId);
      if (existingIdx == -1 &&
          targetLook.items.length >= FittingRoom.maxBoardItems) {
        _errorMessage = 'Mỗi khung tối đa ${FittingRoom.maxBoardItems} món đồ.';
        _notify();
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
        _notify();
      }
      return;
    }

    // Thả ra vùng nháp ngoài Khung.
    final currentScratchpad = scratchpadItems;
    final existingIdx =
        currentScratchpad.indexWhere((e) => e.entryId == snapshot.entryId);
    if (existingIdx == -1 &&
        currentScratchpad.length >= FittingRoom.maxScratchpadItems) {
      _errorMessage =
          'Vùng nháp tối đa ${FittingRoom.maxScratchpadItems} món đồ.';
      _notify();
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
      _notify();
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
        for (var i = 0; i < look.items.length; i++)
          i == idx ? updated : look.items[i],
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
        _notify();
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
      _notify();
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
        ? (looks.where((e) => e.id == fromLookId).firstOrNull?.items ??
            const [])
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
      if (!alreadyInTarget &&
          targetLook.items.length >= FittingRoom.maxBoardItems) {
        _errorMessage = 'Mỗi khung tối đa ${FittingRoom.maxBoardItems} món đồ.';
        _notify();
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
          ? [
              for (final e in targetLook.items)
                e.entryId == entryId ? placed : e,
            ]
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
        _notify();
      }
      return;
    }

    // Moving from a Frame to the scratchpad.
    final currentScratchpad = scratchpadItems;
    final alreadyOnScratch = currentScratchpad.any((e) => e.entryId == entryId);
    if (!alreadyOnScratch &&
        currentScratchpad.length >= FittingRoom.maxScratchpadItems) {
      _errorMessage =
          'Vùng nháp tối đa ${FittingRoom.maxScratchpadItems} món đồ.';
      _notify();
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
        ? [
            for (final e in currentScratchpad)
              e.entryId == entryId ? placed : e,
          ]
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
      _notify();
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
      _notify();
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
      _notify();
    }
  }
}
