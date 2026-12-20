part of 'fitting_room_view_model.dart';

extension FittingRoomViewModelTryOn on FittingRoomViewModel {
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
      _notify();
      return false;
    }
    if (!room.isOpen) {
      _errorMessage = 'Phòng đã đóng.';
      _notify();
      return false;
    }
    if (personMode == TryOnPersonMode.personalPhoto && !shareConsentConfirmed) {
      _errorMessage = 'Vui lòng đồng ý chia sẻ ảnh thử đồ vào phòng chung.';
      _notify();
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

      final targetLook = looks.where((e) => e.id == lookId).firstOrNull;
      final entryIdByGarmentId = <String, String>{
        for (final snap in targetLook?.items ?? const <RoomGarmentSnapshot>[])
          snap.garmentId: snap.entryId,
      };
      final ids = garments
          .map((e) => entryIdByGarmentId[e.id] ?? e.id)
          .toList()
        ..sort();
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
      _notify();
      return true;
    } on ClosetApiException catch (e) {
      _errorMessage = e.message;
      _notify();
      return false;
    } catch (_) {
      _errorMessage = 'Không thể chiếu ảnh AI lên khung bộ đồ lúc này.';
      _notify();
      return false;
    }
  }

  // --- Layer 2 Try-On controls ---

  void setTryOnMode(TryOnPersonMode mode) {
    if (_tryOnMode == mode) return;
    _tryOnMode = mode;
    _errorMessage = null;
    _notify();
  }

  void selectTryOnModel(TryOnModelPreset preset) {
    _selectedModel = preset;
    _tryOnMode = TryOnPersonMode.standardModel;
    _errorMessage = null;
    _notify();
  }

  Future<void> pickPersonalPhoto(PhotoSource source) async {
    _errorMessage = null;
    try {
      final picked = await _photoPicker.pick(source);
      if (picked == null) return;
      if (picked.bytes.length > TryOnService.maxImageBytes) {
        _errorMessage = 'Ảnh cá nhân vượt giới hạn 8 MB. Hãy chọn ảnh nhẹ hơn.';
        _notify();
        return;
      }
      final detected = TryOnService.detectImageMediaType(picked.bytes);
      if (detected == null) {
        _errorMessage = 'Ảnh cần là JPEG, PNG hoặc WebP.';
        _notify();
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
      _notify();
    } catch (_) {
      _errorMessage = 'Không thể mở ảnh từ thiết bị. Vui lòng thử lại.';
      _notify();
    }
  }

  void clearPersonalPhoto() {
    _personalPhoto = null;
    _consentAiTemp = false;
    _consentShareToRoom = false;
    _notify();
  }

  void setConsentAiTemp(bool value) {
    if (_consentAiTemp == value) return;
    _consentAiTemp = value;
    _errorMessage = null;
    _notify();
  }

  void setConsentShareToRoom(bool value) {
    if (_consentShareToRoom == value) return;
    _consentShareToRoom = value;
    _errorMessage = null;
    _notify();
  }

  void resetSheetConsentsIfPersonal() {
    if (_consentAiTemp || _consentShareToRoom) {
      _consentAiTemp = false;
      _consentShareToRoom = false;
      _notify();
    }
  }

  void cancelSharedTryOn() {
    if (!isTryOnRunning) return;
    _tryOnSeq++;
    _tryOnStage = TryOnProgressStage.idle;
    _errorMessage = null;
    _notify();
  }

  Future<bool> runSharedTryOn(List<String> garmentEntryIds) async {
    final room = _activeRoom;
    final look = activeLook;
    final user = _user;
    if (room == null || look == null || user == null || !isHost) {
      _errorMessage = 'Chỉ chủ phòng mới có quyền chạy Thử đồ AI chung.';
      _notify();
      return false;
    }
    if (!room.isOpen) {
      _errorMessage = 'Phòng đã đóng.';
      _notify();
      return false;
    }

    final selected = <RoomGarmentSnapshot>[];
    for (final entryId in garmentEntryIds.take(4)) {
      for (final item in look.items) {
        if (item.entryId == entryId &&
            TryOnService.mapGarmentCategory(item.category) != null) {
          selected.add(item);
          break;
        }
      }
    }
    if (selected.isEmpty) {
      _errorMessage = 'Hãy đặt món đồ hợp lệ lên bộ phối trước khi thử AI.';
      _notify();
      return false;
    }

    if (_tryOnMode == TryOnPersonMode.personalPhoto) {
      if (_personalPhoto == null) {
        _errorMessage = 'Hãy chọn ảnh của bạn trước khi mặc thử.';
        _notify();
        return false;
      }
      if (!_consentAiTemp || !_consentShareToRoom) {
        _errorMessage =
            'Vui lòng xác nhận đủ cả 2 mục đồng ý trước khi thử đồ chung.';
        _notify();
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
          _notify();
          return false;
        }
      }
    }

    final seq = ++_tryOnSeq;
    _errorMessage = null;
    _tryOnFromCache = false;
    _tryOnStage = TryOnProgressStage.preparingImages;
    _notify();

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
      _notify();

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

      final sortedEntryIds = selected.map((e) => e.entryId).toList()..sort();
      final joinedEntryIds = sortedEntryIds.join(',');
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
      final keptCache =
          nextCache.take(FittingRoom.maxTryOnCache).toList(growable: false);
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
      _notify();
      return true;
    } on ClosetApiException catch (e) {
      if (seq != _tryOnSeq) return false;
      _tryOnStage = TryOnProgressStage.idle;
      _errorMessage = e.message;
      _notify();
      return false;
    } catch (_) {
      if (seq != _tryOnSeq) return false;
      _tryOnStage = TryOnProgressStage.idle;
      _errorMessage = 'Không thể thử đồ AI cho phòng lúc này. Vui lòng thử lại.';
      _notify();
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
      _notify();
    } catch (_) {
      _errorMessage = 'Không thể xóa ảnh thử đồ khỏi phòng.';
      _notify();
    }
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
    if (result.contentType.contains('jpeg') ||
        result.contentType.contains('jpg')) {
      return MediaType('image', 'jpeg');
    }
    if (result.contentType.contains('webp')) {
      return MediaType('image', 'webp');
    }
    return MediaType('image', 'png');
  }
}
