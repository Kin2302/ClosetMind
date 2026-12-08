import 'package:flutter/foundation.dart';

import '../../../../data/services/closet_api_client.dart';
import '../../../../data/services/gallery_saver_service.dart';
import '../../../../data/services/garment_photo_picker.dart';
import '../../../../data/services/try_on_service.dart';
import '../../../../domain/models/garment_item.dart';

enum TryOnPersonMode { standardModel, personalPhoto }

enum TryOnProgressStage { idle, preparingImages, processingGpu, completed }

@immutable
class TryOnSessionEntry {
  const TryOnSessionEntry({
    required this.id,
    required this.cacheKey,
    required this.beforeBytes,
    required this.resultBytes,
    required this.contentType,
    required this.fromCache,
    required this.garmentNames,
    this.partialNotice,
    required this.createdAt,
  });

  final String id;
  final String cacheKey;
  final Uint8List beforeBytes;
  final Uint8List resultBytes;
  final String contentType;
  final bool fromCache;
  final List<String> garmentNames;
  final String? partialNotice;
  final DateTime createdAt;
}

class TryOnViewModel extends ChangeNotifier {
  TryOnViewModel({
    required this._tryOnService,
    required this._imageLoader,
    required this._photoPicker,
    GallerySaverService? gallerySaver,
  }) : _gallerySaver = gallerySaver ?? MethodChannelGallerySaverService();

  final TryOnService _tryOnService;
  final TryOnImageLoader _imageLoader;
  final GarmentPhotoPicker _photoPicker;
  final GallerySaverService _gallerySaver;

  static const int maxOutfitItems = 4;
  static const int maxSessionHistory = 10;

  String? _uid;
  List<GarmentItem> _allItems = const [];
  List<String> _selectedGarmentIds = const [];

  TryOnPersonMode _mode = TryOnPersonMode.standardModel;
  TryOnModelPreset _selectedModel = kStandardTryOnModels.first;
  PickedPhoto? _personalPhoto;
  bool _personalPhotoConsented = false;

  TryOnProgressStage _stage = TryOnProgressStage.idle;
  Uint8List? _beforeBytes;
  Uint8List? _resultBytes;
  String _resultContentType = 'image/png';
  bool _resultFromCache = false;
  bool _isSavingResult = false;
  String? _lastPartialNotice;
  String? _errorMessage;

  int _requestSeq = 0;
  int _historySeq = 0;
  String? _activeHistoryId;
  final List<TryOnSessionEntry> _sessionHistory = [];
  final Map<String, ({Uint8List before, TryOnRunResult result})> _sessionCache = {};

  List<GarmentItem> get supportedGarments => _allItems
      .where(TryOnService.isOutfitGarmentSupported)
      .toList(growable: false);

  List<GarmentItem> get selectedGarments {
    final supportedById = {for (final item in supportedGarments) item.id: item};
    return [
      for (final id in _selectedGarmentIds)
        if (supportedById[id] != null) supportedById[id]!,
    ];
  }

  GarmentItem? get selectedGarment {
    final selected = selectedGarments;
    return selected.isNotEmpty ? selected.first : null;
  }

  String get selectedCountLabel =>
      '${selectedGarments.length}/$maxOutfitItems món';

  TryOnPersonMode get mode => _mode;
  TryOnModelPreset get selectedModel => _selectedModel;
  PickedPhoto? get personalPhoto => _personalPhoto;
  bool get personalPhotoConsented => _personalPhotoConsented;

  TryOnProgressStage get stage => _stage;
  bool get isRunning =>
      _stage == TryOnProgressStage.preparingImages ||
      _stage == TryOnProgressStage.processingGpu;
  Uint8List? get beforeBytes => _beforeBytes;
  Uint8List? get resultBytes => _resultBytes;
  String get resultContentType => _resultContentType;
  bool get hasResult => _beforeBytes != null && _resultBytes != null;
  bool get resultFromCache => _resultFromCache;
  bool get isSavingResult => _isSavingResult;
  String? get lastPartialNotice => _lastPartialNotice;
  String? get errorMessage => _errorMessage;
  List<TryOnSessionEntry> get sessionHistory =>
      List<TryOnSessionEntry>.unmodifiable(_sessionHistory);
  String? get activeHistoryId => _activeHistoryId;

  bool get hasValidPerson {
    if (_mode == TryOnPersonMode.standardModel) return true;
    return _personalPhoto != null;
  }

  bool get canRunTryOn {
    if (isRunning || selectedGarments.isEmpty) return false;
    if (_mode == TryOnPersonMode.standardModel) return true;
    return _personalPhoto != null && _personalPhotoConsented;
  }

  bool get needsPersonalPhotoConsent =>
      _mode == TryOnPersonMode.personalPhoto &&
      _personalPhoto != null &&
      !_personalPhotoConsented;

  /// True when the primary "Mặc thử AI" button should be interactive
  /// (either ready to run immediately or ready to open the consent sheet).
  bool get canTriggerTryOn =>
      !isRunning && selectedGarments.isEmpty == false && hasValidPerson;

  void bindUser(String? uid) {
    if (_uid == uid) return;
    _uid = uid;
    _requestSeq++;
    _personalPhoto = null;
    _personalPhotoConsented = false;
    _selectedGarmentIds = const [];
    _clearResultInternal();
    _sessionHistory.clear();
    _activeHistoryId = null;
    _sessionCache.clear();
    _errorMessage = null;
    notifyListeners();
  }

  void updateItems(List<GarmentItem> items) {
    if (identical(items, _allItems)) return;
    _allItems = items;
    final supported = supportedGarments;
    final supportedIds = supported.map((e) => e.id).toSet();
    final filtered = _selectedGarmentIds
        .where(supportedIds.contains)
        .toList(growable: false);
    if (filtered.length != _selectedGarmentIds.length) {
      _selectedGarmentIds = filtered;
      _requestSeq++;
      _clearResultInternal();
    }
    if (_selectedGarmentIds.isEmpty && supported.isNotEmpty) {
      final defaultItem = supported.firstWhere(
        TryOnService.isGarmentSupported,
        orElse: () => supported.first,
      );
      _selectedGarmentIds = [defaultItem.id];
    }
    notifyListeners();
  }

  void setMode(TryOnPersonMode next) {
    if (_mode == next) return;
    _requestSeq++;
    _mode = next;
    _errorMessage = null;
    _clearResultInternal();
    notifyListeners();
  }

  void selectModel(TryOnModelPreset preset) {
    if (_selectedModel.id == preset.id && _mode == TryOnPersonMode.standardModel) {
      return;
    }
    _requestSeq++;
    _selectedModel = preset;
    _mode = TryOnPersonMode.standardModel;
    _errorMessage = null;
    _clearResultInternal();
    notifyListeners();
  }

  void toggleGarment(GarmentItem item) {
    if (TryOnService.mapOutfitCategory(item.category) == null) return;
    final nextItems = TryOnService.applyOutfitSlotSelection<GarmentItem>(
      selectedGarments,
      item,
      idOf: (e) => e.id,
      categoryOf: (e) => e.category,
      maxItems: maxOutfitItems,
    );
    _requestSeq++;
    _selectedGarmentIds = nextItems.map((e) => e.id).toList(growable: false);
    _errorMessage = null;
    _clearResultInternal();
    notifyListeners();
  }

  void selectGarmentById(String garmentId) {
    for (final item in supportedGarments) {
      if (item.id == garmentId) {
        toggleGarment(item);
        return;
      }
    }
  }

  /// Selects an outfit by garment IDs (e.g. from Weekly Planner "Thử AI").
  bool selectOutfitByIds(List<String> garmentIds) {
    final supportedById = {for (final item in supportedGarments) item.id: item};
    var selected = <GarmentItem>[];
    for (final id in garmentIds) {
      final item = supportedById[id];
      if (item == null) continue;
      selected = TryOnService.applyOutfitSlotSelection<GarmentItem>(
        selected,
        item,
        idOf: (e) => e.id,
        categoryOf: (e) => e.category,
        maxItems: maxOutfitItems,
      );
    }
    if (selected.isEmpty) return false;
    _requestSeq++;
    _selectedGarmentIds = selected.map((e) => e.id).toList(growable: false);
    _errorMessage = null;
    _clearResultInternal();
    notifyListeners();
    return true;
  }

  void clearSelection() {
    if (_selectedGarmentIds.isEmpty) return;
    _requestSeq++;
    _selectedGarmentIds = const [];
    _errorMessage = null;
    _clearResultInternal();
    notifyListeners();
  }

  /// Seeds a scoped Try-On session with garments from a Shared Fitting Room frame.
  void seedRoomOutfit(List<GarmentItem> items) {
    _requestSeq++;
    _allItems = List<GarmentItem>.unmodifiable(items);
    var selected = <GarmentItem>[];
    for (final item in supportedGarments) {
      selected = TryOnService.applyOutfitSlotSelection<GarmentItem>(
        selected,
        item,
        idOf: (e) => e.id,
        categoryOf: (e) => e.category,
        maxItems: maxOutfitItems,
      );
    }
    _selectedGarmentIds = selected.map((e) => e.id).toList(growable: false);
    _errorMessage = null;
    _clearResultInternal();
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
      _requestSeq++;
      _mode = TryOnPersonMode.personalPhoto;
      _personalPhoto = PickedPhoto(
        path: picked.path,
        bytes: picked.bytes,
        filename: picked.filename,
        contentType: detected,
      );
      // Bắt buộc reset consent mỗi khi đổi ảnh cá nhân mới.
      _personalPhotoConsented = false;
      _clearResultInternal();
      notifyListeners();
    } catch (_) {
      _errorMessage = 'Không thể mở ảnh từ thiết bị. Vui lòng thử lại.';
      notifyListeners();
    }
  }

  void clearPersonalPhoto() {
    _requestSeq++;
    _personalPhoto = null;
    _personalPhotoConsented = false;
    _errorMessage = null;
    _clearResultInternal();
    notifyListeners();
  }

  void setPersonalPhotoConsent(bool value) {
    if (_personalPhotoConsented == value) return;
    _personalPhotoConsented = value;
    _errorMessage = null;
    notifyListeners();
  }

  void clearResult() {
    _requestSeq++;
    _clearResultInternal();
    notifyListeners();
  }

  void cancelTryOn() {
    if (!isRunning) return;
    _requestSeq++;
    _stage = TryOnProgressStage.idle;
    _errorMessage = null;
    notifyListeners();
  }

  void clearError() {
    if (_errorMessage == null) return;
    _errorMessage = null;
    notifyListeners();
  }

  Future<void> runTryOn() async {
    final garments = selectedGarments;
    if (garments.isEmpty) {
      _errorMessage = 'Hãy chọn ít nhất 1 món đồ để mặc thử.';
      notifyListeners();
      return;
    }

    if (_mode == TryOnPersonMode.personalPhoto) {
      if (_personalPhoto == null) {
        _errorMessage = 'Hãy chọn ảnh của bạn trước khi mặc thử.';
        notifyListeners();
        return;
      }
      if (!_personalPhotoConsented) {
        _errorMessage =
            'Vui lòng xác nhận đồng ý gửi ảnh tạm lên máy chủ AI trước khi thử đồ.';
        notifyListeners();
        return;
      }
    }

    if (isRunning) return;

    final seq = ++_requestSeq;
    final cacheKey = _buildCacheKey(garments);
    final cached = _sessionCache[cacheKey];
    if (cached != null) {
      final entry = _recordHistoryEntry(
        cacheKey: cacheKey,
        beforeBytes: cached.before,
        result: cached.result,
        garments: garments,
      );
      _beforeBytes = entry.beforeBytes;
      _resultBytes = entry.resultBytes;
      _resultContentType = entry.contentType;
      _resultFromCache = true;
      _lastPartialNotice = entry.partialNotice;
      _activeHistoryId = entry.id;
      _stage = TryOnProgressStage.completed;
      _errorMessage = null;
      notifyListeners();
      return;
    }

    _errorMessage = null;
    _resultBytes = null;
    _resultFromCache = false;
    _lastPartialNotice = null;
    _stage = TryOnProgressStage.preparingImages;
    notifyListeners();

    try {
      final personLoaded = await _loadPersonBytes();
      if (seq != _requestSeq) return;

      final loadedGarments = <LoadedImageBytes>[];
      for (final g in garments) {
        loadedGarments.add(await _imageLoader.loadGarment(g));
        if (seq != _requestSeq) return;
      }

      _beforeBytes = personLoaded.bytes;
      _stage = TryOnProgressStage.processingGpu;
      notifyListeners();

      final single = garments.length == 1 ? garments.first : null;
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
          for (var i = 0; i < garments.length; i++)
            OutfitTryOnItem(
              image: loadedGarments[i],
              category: TryOnService.mapOutfitCategory(garments[i].category)!,
              garmentPhotoType: 'flat-lay',
            ),
        ];
        result = await _tryOnService.tryOnOutfit(
          personImage: personLoaded,
          items: outfitItems,
        );
      }
      if (seq != _requestSeq) return;

      _sessionCache[cacheKey] = (before: personLoaded.bytes, result: result);
      final entry = _recordHistoryEntry(
        cacheKey: cacheKey,
        beforeBytes: personLoaded.bytes,
        result: result,
        garments: garments,
      );
      _beforeBytes = entry.beforeBytes;
      _resultBytes = entry.resultBytes;
      _resultContentType = entry.contentType;
      _resultFromCache = entry.fromCache;
      _lastPartialNotice = entry.partialNotice;
      _activeHistoryId = entry.id;
      _stage = TryOnProgressStage.completed;
    } on ClosetApiException catch (e) {
      if (seq != _requestSeq) return;
      _stage = TryOnProgressStage.idle;
      _errorMessage = e.message;
    } catch (_) {
      if (seq != _requestSeq) return;
      _stage = TryOnProgressStage.idle;
      _errorMessage = 'Không thể thử đồ lúc này. Vui lòng thử lại sau.';
    } finally {
      if (seq == _requestSeq) {
        notifyListeners();
      }
    }
  }

  Future<LoadedImageBytes> _loadPersonBytes() async {
    if (_mode == TryOnPersonMode.standardModel) {
      return _imageLoader.loadAsset(_selectedModel.assetPath);
    }
    final photo = _personalPhoto!;
    return LoadedImageBytes(
      bytes: photo.bytes,
      filename: photo.filename,
      contentType: photo.contentType,
    );
  }

  String _buildCacheKey(List<GarmentItem> garments) {
    final personKey = _mode == TryOnPersonMode.standardModel
        ? 'model:${_selectedModel.id}'
        : 'personal:${_personalPhoto?.path}:${_personalPhoto?.bytes.length}';
    final ids = garments.map((e) => '${e.id}:${e.category}').toList()..sort();
    return '$personKey|${ids.join(",")}|flat-lay';
  }

  void selectHistoryEntry(String id) {
    if (isRunning) return;
    for (final entry in _sessionHistory) {
      if (entry.id == id) {
        _beforeBytes = entry.beforeBytes;
        _resultBytes = entry.resultBytes;
        _resultContentType = entry.contentType;
        _resultFromCache = entry.fromCache;
        _lastPartialNotice = entry.partialNotice;
        _activeHistoryId = entry.id;
        _errorMessage = null;
        _stage = TryOnProgressStage.completed;
        notifyListeners();
        return;
      }
    }
  }

  Future<bool> saveCurrentResultToGallery() async {
    final bytes = _resultBytes;
    if (bytes == null || bytes.isEmpty || _isSavingResult) return false;
    _isSavingResult = true;
    _errorMessage = null;
    notifyListeners();
    try {
      final lower = _resultContentType.toLowerCase();
      final ext = lower.contains('jpeg') || lower.contains('jpg')
          ? 'jpg'
          : lower.contains('webp')
          ? 'webp'
          : 'png';
      final stamp = DateTime.now().millisecondsSinceEpoch;
      await _gallerySaver.saveTryOnImage(
        bytes: bytes,
        filename: 'closetmind_tryon_$stamp.$ext',
        contentType: _resultContentType,
      );
      return true;
    } on ClosetApiException catch (e) {
      _errorMessage = e.message;
      return false;
    } catch (_) {
      _errorMessage = 'Không thể lưu ảnh vào Thư viện ảnh. Vui lòng thử lại.';
      return false;
    } finally {
      _isSavingResult = false;
      notifyListeners();
    }
  }

  TryOnSessionEntry _recordHistoryEntry({
    required String cacheKey,
    required Uint8List beforeBytes,
    required TryOnRunResult result,
    required List<GarmentItem> garments,
  }) {
    _sessionHistory.removeWhere((e) => e.cacheKey == cacheKey);
    final entry = TryOnSessionEntry(
      id: 'tryon_${++_historySeq}',
      cacheKey: cacheKey,
      beforeBytes: beforeBytes,
      resultBytes: result.imageBytes,
      contentType: result.contentType,
      fromCache: result.fromCache,
      garmentNames: garments.map((e) => e.name).toList(growable: false),
      partialNotice: result.partialNotice,
      createdAt: DateTime.now(),
    );
    _sessionHistory.insert(0, entry);
    if (_sessionHistory.length > maxSessionHistory) {
      _sessionHistory.removeRange(maxSessionHistory, _sessionHistory.length);
    }
    return entry;
  }

  void _clearResultInternal() {
    _stage = TryOnProgressStage.idle;
    _beforeBytes = null;
    _resultBytes = null;
    _resultContentType = 'image/png';
    _resultFromCache = false;
    _lastPartialNotice = null;
    _activeHistoryId = null;
  }

  @override
  void dispose() {
    _requestSeq++;
    super.dispose();
  }
}
