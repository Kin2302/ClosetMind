import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:http_parser/http_parser.dart';

import '../../../../data/repositories/wardrobe_repository.dart';
import '../../../../data/services/closet_api_client.dart';
import '../../../../data/services/cloudinary_media_service.dart';
import '../../../../data/services/garment_embed_service.dart';
import '../../../../data/services/garment_photo_picker.dart';
import '../../../../data/services/garment_recognition_service.dart';
import '../../../../data/services/subject_segmentation_service.dart';
import '../../../../domain/models/fashion_ai_models.dart';
import '../../../../domain/models/garment_item.dart';
import '../../../../domain/models/garment_recognition_result.dart';
import '../../../../domain/models/wardrobe_catalog.dart';

enum EditorNoticeTone { info, success, warning }

@immutable
class EditorNotice {
  const EditorNotice({required this.message, required this.tone});

  final String message;
  final EditorNoticeTone tone;
}

class GarmentEditorViewModel extends ChangeNotifier {
  GarmentEditorViewModel({
    required this.uid,
    required this._wardrobeRepository,
    required this._mediaUploadService,
    required this._recognitionService,
    required this._segmentationService,
    required this._photoPicker,
    this._embedService,
    GarmentItem? initialItem,
    String? initialCategory,
  }) : _initialItem = initialItem {
    if (initialItem != null) {
      _name = initialItem.name;
      _category = _validEditableCategory(initialItem.category);
      _subcategory = initialItem.subcategory ?? '';
      _colors = List<String>.from(initialItem.colors);
      _pattern = initialItem.pattern;
      _fit = initialItem.fit;
      _formality = initialItem.formality;
      _weatherWeight = initialItem.weatherWeight;
      _occasions = List<String>.from(initialItem.occasions);
      _details = List<String>.from(initialItem.details);
      _styleTags = List<String>.from(initialItem.styleTags);
      _priceText = initialItem.price != null ? initialItem.price.toString() : '';
      _existingImageUrl = initialItem.imageUrl;
      _existingImagePublicId = initialItem.imagePublicId;
      _existingLocalAssetPath = initialItem.localAssetPath;
    } else if (initialCategory != null && initialCategory.isNotEmpty) {
      _category = _validEditableCategory(initialCategory);
    }
  }

  static const int maxColors = 5;
  static const int maxDetails = 6;
  static const int maxStyleTags = 5;

  final String uid;
  final WardrobeRepository _wardrobeRepository;
  final MediaUploadService _mediaUploadService;
  final GarmentRecognitionService _recognitionService;
  final SubjectSegmentationService _segmentationService;
  final GarmentPhotoPicker _photoPicker;
  final GarmentEmbedService? _embedService;
  final GarmentItem? _initialItem;

  bool _disposed = false;
  int _processGeneration = 0;

  // Hidden Fashion AI metadata (never exposed to UI).
  String? _recognizedEnLabel;
  List<String> _recognizedLifeTags = const [];
  GarmentSemanticSnapshot? _recognizedBaseline;

  bool get isEditMode => _initialItem != null;

  // Image state
  Uint8List? _originalBytes;
  String? _originalFilename;
  MediaType? _originalContentType;
  Uint8List? _cutoutBytes;
  bool _useCutout = true;
  String? _existingImageUrl;
  String? _existingImagePublicId;
  String? _existingLocalAssetPath;

  Uint8List? get originalBytes => _originalBytes;
  Uint8List? get cutoutBytes => _cutoutBytes;
  bool get hasCutout => _cutoutBytes != null;
  bool get useCutout => _useCutout && _cutoutBytes != null;
  String? get existingImageUrl => _existingImageUrl;
  String? get existingLocalAssetPath => _existingLocalAssetPath;

  Uint8List? get activeImageBytes =>
      useCutout ? _cutoutBytes : _originalBytes;

  bool get hasLocalPhoto => _originalBytes != null;
  bool get hasImage =>
      activeImageBytes != null ||
      (_existingImageUrl != null && _existingImageUrl!.isNotEmpty) ||
      (_existingLocalAssetPath != null && _existingLocalAssetPath!.isNotEmpty);

  // Editable form state
  String _name = '';
  String _category = 'top';
  String _subcategory = '';
  List<String> _colors = [];
  String? _pattern;
  String? _fit;
  String? _formality;
  String? _weatherWeight;
  List<String> _occasions = [];
  List<String> _details = [];
  List<String> _styleTags = [];
  String _priceText = '';

  String get name => _name;
  String get category => _category;
  String get subcategory => _subcategory;
  List<String> get colors => List<String>.unmodifiable(_colors);
  String? get pattern => _pattern;
  String? get fit => _fit;
  String? get formality => _formality;
  String? get weatherWeight => _weatherWeight;
  List<String> get occasions => List<String>.unmodifiable(_occasions);
  List<String> get details => List<String>.unmodifiable(_details);
  List<String> get styleTags => List<String>.unmodifiable(_styleTags);
  String get priceText => _priceText;

  // Progress / feedback state
  bool _isSegmenting = false;
  bool _isRecognizing = false;
  bool _isSaving = false;
  EditorNotice? _notice;
  String? _errorMessage;
  int _aiFillRevision = 0;

  bool get isSegmenting => _isSegmenting;
  bool get isRecognizing => _isRecognizing;
  bool get isSaving => _isSaving;
  bool get isBusy => _isSegmenting || _isRecognizing || _isSaving;
  EditorNotice? get notice => _notice;
  String? get errorMessage => _errorMessage;

  /// Increments whenever AI fills text fields so the view can sync TextEditingControllers.
  int get aiFillRevision => _aiFillRevision;

  List<String> get advancedSummaryChips {
    final chips = <String>[];
    if (_subcategory.trim().isNotEmpty) chips.add(_subcategory.trim());
    final patternLabel = WardrobeCatalog.patternLabel(_pattern);
    if (patternLabel != null) chips.add(patternLabel);
    final fitLabel = WardrobeCatalog.fitLabel(_fit);
    if (fitLabel != null) chips.add(fitLabel);
    final formalityLabel = WardrobeCatalog.formalityLabel(_formality);
    if (formalityLabel != null) chips.add(formalityLabel);
    final weatherLabel = WardrobeCatalog.weatherWeightLabel(_weatherWeight);
    if (weatherLabel != null) chips.add(weatherLabel);
    if (_details.isNotEmpty) chips.add('${_details.length} chi tiết');
    if (_styleTags.isNotEmpty) chips.add('${_styleTags.length} phong cách');
    final parsedPrice = _parsePrice(_priceText);
    if (parsedPrice != null) chips.add(WardrobeCatalog.formatVnd(parsedPrice));
    return chips;
  }

  Future<void> pickPhoto(PhotoSource source) async {
    if (_isSaving) return;
    _errorMessage = null;

    PickedPhoto? picked;
    try {
      picked = await _photoPicker.pick(source);
    } catch (_) {
      _errorMessage =
          'Không thể mở máy ảnh hoặc thư viện ảnh. Hãy kiểm tra quyền truy cập.';
      _safeNotify();
      return;
    }
    if (picked == null || _disposed) return;

    final gen = ++_processGeneration;
    _originalBytes = picked.bytes;
    _originalFilename = picked.filename;
    _originalContentType = picked.contentType;
    _cutoutBytes = null;
    _useCutout = true;
    _notice = null;
    _isSegmenting = true;
    _safeNotify();

    Uint8List? segmented;
    try {
      segmented = await _segmentationService.removeBackground(picked.path);
    } catch (_) {
      segmented = null;
    }
    if (_disposed || gen != _processGeneration) return;

    _isSegmenting = false;
    String? fallbackNote;
    if (segmented != null && segmented.isNotEmpty) {
      _cutoutBytes = segmented;
      _useCutout = true;
    } else {
      _cutoutBytes = null;
      _useCutout = false;
      fallbackNote = 'Chưa tách nền tự động được — đang dùng ảnh gốc.';
    }
    _safeNotify();

    await _recognizeActivePhoto(gen, fallbackNote: fallbackNote);
  }

  Future<void> rescanWithAi() async {
    if (!hasLocalPhoto || isBusy) return;
    final gen = ++_processGeneration;
    await _recognizeActivePhoto(gen);
  }

  Future<void> _recognizeActivePhoto(int gen, {String? fallbackNote}) async {
    final bytes = activeImageBytes;
    if (bytes == null || bytes.isEmpty) return;

    _isRecognizing = true;
    _errorMessage = null;
    _safeNotify();

    try {
      final result = await _recognitionService.recognize(
        bytes: bytes,
        filename: useCutout
            ? 'garment_cutout.png'
            : (_originalFilename ?? 'garment.jpg'),
        contentType: useCutout
            ? MediaType('image', 'png')
            : (_originalContentType ?? MediaType('image', 'jpeg')),
      );
      if (_disposed || gen != _processGeneration) return;

      _applyRecognitionResult(result, fallbackNote: fallbackNote);
    } on ClosetApiException catch (error) {
      if (_disposed || gen != _processGeneration) return;
      _notice = EditorNotice(
        message: _combineNote(
          fallbackNote,
          '${error.message} Bạn vẫn có thể tự điền thông tin bên dưới.',
        ),
        tone: EditorNoticeTone.warning,
      );
    } catch (_) {
      if (_disposed || gen != _processGeneration) return;
      _notice = EditorNotice(
        message: _combineNote(
          fallbackNote,
          'Chưa kết nối được AI nhận diện. Bạn vẫn có thể tự điền và lưu món.',
        ),
        tone: EditorNoticeTone.warning,
      );
    } finally {
      if (!_disposed && gen == _processGeneration) {
        _isRecognizing = false;
        _safeNotify();
      }
    }
  }

  void _applyRecognitionResult(
    GarmentRecognitionResult result, {
    String? fallbackNote,
  }) {
    if (!result.isSingle) {
      _notice = EditorNotice(
        message: _combineNote(fallbackNote, result.nonSingleMessage!),
        tone: EditorNoticeTone.warning,
      );
      return;
    }

    if (result.name.isNotEmpty) {
      _name = result.name;
    }
    if (result.category != 'unknown' &&
        WardrobeCatalog.editableCategories.contains(result.category)) {
      _category = result.category;
    }
    _subcategory = result.subcategory ?? '';
    if (result.colors.isNotEmpty) {
      _colors = result.colors
          .where(WardrobeCatalog.colorLabels.containsKey)
          .take(maxColors)
          .toList();
    }
    _pattern = WardrobeCatalog.patternLabels.containsKey(result.pattern)
        ? result.pattern
        : null;
    _fit = WardrobeCatalog.fitLabels.containsKey(result.fit)
        ? result.fit
        : null;
    _formality = WardrobeCatalog.formalityLabels.containsKey(result.formality)
        ? result.formality
        : null;
    _weatherWeight =
        WardrobeCatalog.weatherWeightLabels.containsKey(result.weatherWeight)
        ? result.weatherWeight
        : null;
    _details = result.details.take(maxDetails).toList();
    _styleTags = result.styleTags.take(maxStyleTags).toList();
    _recognizedEnLabel = result.enLabel;
    _recognizedLifeTags = result.lifeTags;
    _recognizedBaseline = _currentSemanticSnapshot();
    _aiFillRevision++;

    _notice = EditorNotice(
      message: _combineNote(
        fallbackNote,
        'AI đã tự điền thông tin — hãy kiểm tra và chỉnh lại nếu chưa đúng.',
      ),
      tone: fallbackNote == null
          ? EditorNoticeTone.success
          : EditorNoticeTone.info,
    );
  }

  void setUseCutout(bool value) {
    if (!hasCutout || _useCutout == value || isBusy) return;
    _useCutout = value;
    _safeNotify();
  }

  void setName(String value) {
    _name = value;
    _errorMessage = null;
  }

  void setCategory(String value) {
    if (_category == value) return;
    _category = value;
    _errorMessage = null;
    _safeNotify();
  }

  void setSubcategory(String value) {
    _subcategory = value;
  }

  void toggleColor(String code) {
    if (_colors.contains(code)) {
      _colors.remove(code);
    } else {
      if (_colors.length >= maxColors) {
        _errorMessage = 'Chỉ chọn tối đa $maxColors màu cho một món đồ.';
        _safeNotify();
        return;
      }
      _colors.add(code);
    }
    _errorMessage = null;
    _safeNotify();
  }

  void toggleOccasion(String code) {
    if (_occasions.contains(code)) {
      _occasions.remove(code);
    } else {
      _occasions.add(code);
    }
    _safeNotify();
  }

  void setPattern(String? value) {
    _pattern = _pattern == value ? null : value;
    _safeNotify();
  }

  void setFit(String? value) {
    _fit = _fit == value ? null : value;
    _safeNotify();
  }

  void setFormality(String? value) {
    _formality = _formality == value ? null : value;
    _safeNotify();
  }

  void setWeatherWeight(String? value) {
    _weatherWeight = _weatherWeight == value ? null : value;
    _safeNotify();
  }

  void addDetail(String raw) {
    final value = raw.trim();
    if (value.isEmpty || _details.length >= maxDetails) return;
    if (_details.any((e) => e.toLowerCase() == value.toLowerCase())) return;
    _details.add(value);
    _safeNotify();
  }

  void removeDetail(String value) {
    if (_details.remove(value)) _safeNotify();
  }

  void addStyleTag(String raw) {
    final value = raw.trim();
    if (value.isEmpty || _styleTags.length >= maxStyleTags) return;
    if (_styleTags.any((e) => e.toLowerCase() == value.toLowerCase())) return;
    _styleTags.add(value);
    _safeNotify();
  }

  void removeStyleTag(String value) {
    if (_styleTags.remove(value)) _safeNotify();
  }

  void setPriceText(String value) {
    _priceText = value;
    _errorMessage = null;
  }

  void clearError() {
    if (_errorMessage == null) return;
    _errorMessage = null;
    _safeNotify();
  }

  GarmentSemanticSnapshot _currentSemanticSnapshot() {
    final trimmedSub = _subcategory.trim();
    return GarmentSemanticSnapshot(
      name: _name.trim(),
      category: _category,
      subcategory: trimmedSub.isEmpty ? null : trimmedSub,
      colors: List<String>.unmodifiable(_colors),
      pattern: _pattern,
      fit: _fit,
      formality: _formality,
      weatherWeight: _weatherWeight,
      details: List<String>.unmodifiable(_details),
      styleTags: List<String>.unmodifiable(_styleTags),
    );
  }

  Future<bool> save() async {
    if (isBusy) return false;

    final cleanName = _name.trim();
    if (!hasImage) {
      _errorMessage = 'Vui lòng chụp hoặc chọn ảnh món đồ trước khi lưu.';
      _safeNotify();
      return false;
    }
    if (cleanName.isEmpty) {
      _errorMessage = 'Vui lòng nhập tên món đồ.';
      _safeNotify();
      return false;
    }
    if (cleanName.length > 120) {
      _errorMessage = 'Tên món đồ tối đa 120 ký tự.';
      _safeNotify();
      return false;
    }

    final cleanPriceRaw = _priceText.replaceAll(RegExp(r'[\s.,]'), '');
    int? parsedPrice;
    if (cleanPriceRaw.isNotEmpty) {
      parsedPrice = int.tryParse(cleanPriceRaw);
      if (parsedPrice == null || parsedPrice < 0 || parsedPrice > 1000000000) {
        _errorMessage = 'Giá mua cần là số nguyên từ 0 đến 1.000.000.000 VNĐ.';
        _safeNotify();
        return false;
      }
    }

    _isSaving = true;
    _errorMessage = null;
    _safeNotify();

    UploadedMedia? newlyUploaded;
    try {
      final bytesToUpload = activeImageBytes;
      if (bytesToUpload != null) {
        newlyUploaded = await _mediaUploadService.uploadGarmentImage(
          bytes: bytesToUpload,
          filename: useCutout
              ? 'garment_cutout.png'
              : (_originalFilename ?? 'garment.jpg'),
          contentType: useCutout
              ? MediaType('image', 'png')
              : (_originalContentType ?? MediaType('image', 'jpeg')),
        );
      }

      final now = DateTime.now();
      final existing = _initialItem;
      final currentSnapshot = _currentSemanticSnapshot();

      String? nextEnLabel;
      List<String> nextLifeTags = const [];
      bool refreshMetadata;
      if (_recognizedBaseline != null) {
        if (hasSemanticGarmentChanged(_recognizedBaseline!, currentSnapshot)) {
          nextEnLabel = null;
          nextLifeTags = const [];
          refreshMetadata = true;
        } else {
          nextEnLabel = _recognizedEnLabel;
          nextLifeTags = _recognizedLifeTags;
          refreshMetadata = false;
        }
      } else if (existing != null) {
        if (hasSemanticGarmentChanged(
          GarmentSemanticSnapshot.fromGarment(existing),
          currentSnapshot,
        )) {
          nextEnLabel = null;
          nextLifeTags = const [];
          refreshMetadata = true;
        } else {
          nextEnLabel = existing.enLabel;
          nextLifeTags = existing.lifeTags ?? const [];
          refreshMetadata = false;
        }
      } else {
        nextEnLabel = null;
        nextLifeTags = const [];
        refreshMetadata = true;
      }

      final canKeepMeta =
          !refreshMetadata && isEmbeddableCategory(currentSnapshot.category);

      final item = GarmentItem(
        id: existing?.id ?? '',
        name: cleanName,
        category: _category,
        subcategory: _subcategory.trim().isEmpty ? null : _subcategory.trim(),
        colors: List<String>.unmodifiable(_colors),
        pattern: _pattern,
        fit: _fit,
        formality: _formality,
        weatherWeight: _weatherWeight,
        details: List<String>.unmodifiable(_details),
        styleTags: List<String>.unmodifiable(_styleTags),
        occasions: List<String>.unmodifiable(_occasions),
        imageUrl: newlyUploaded?.secureUrl ?? _existingImageUrl,
        imagePublicId: newlyUploaded?.publicId ?? _existingImagePublicId,
        localAssetPath: newlyUploaded != null ? null : _existingLocalAssetPath,
        isFavorite: existing?.isFavorite ?? false,
        isSample: existing?.isSample ?? false,
        wearCount: existing?.wearCount ?? 0,
        lastWornAt: existing?.lastWornAt,
        price: parsedPrice,
        enLabel: canKeepMeta ? nextEnLabel : null,
        lifeTags: canKeepMeta && nextLifeTags.isNotEmpty ? nextLifeTags : null,
        embeddingInt8Base64: existing?.embeddingInt8Base64,
        scale: existing?.scale,
        embeddingModelVersion: existing?.embeddingModelVersion,
        createdAt: existing?.createdAt ?? now,
        updatedAt: now,
      );

      if (isEditMode && existing != null) {
        final changingToNonEmbeddable = !isEmbeddableCategory(
          currentSnapshot.category,
        );
        final replaceImage = newlyUploaded != null;
        final needsReembed =
            !existing.isSample &&
            !changingToNonEmbeddable &&
            shouldReembedGarment(
              existing,
              currentSnapshot,
              replaceImage: replaceImage,
            );
        if (changingToNonEmbeddable) {
          _embedService?.cancelPending(existing.id);
        }

        await _wardrobeRepository.updateGarment(
          uid,
          item,
          clearEmbedding: changingToNonEmbeddable,
          updateHiddenMetadata: !changingToNonEmbeddable && needsReembed,
        );
        // Best-effort cleanup of replaced Cloudinary image after Firestore succeeds.
        final oldPublicId = _existingImagePublicId?.trim();
        if (newlyUploaded != null &&
            oldPublicId != null &&
            oldPublicId.isNotEmpty &&
            oldPublicId != newlyUploaded.publicId) {
          try {
            await _mediaUploadService.deleteMedia(oldPublicId);
          } catch (_) {}
        }

        if (needsReembed) {
          unawaited(
            _embedService?.embedInBackground(
              uid: uid,
              garmentId: existing.id,
              isSample: existing.isSample,
              snapshot: currentSnapshot,
              imageUrl: item.imageUrl,
              enLabel: refreshMetadata ? null : nextEnLabel,
              lifeTags: refreshMetadata ? null : nextLifeTags,
              refreshMetadata: refreshMetadata,
            ),
          );
        }
      } else {
        final created = await _wardrobeRepository.createGarment(uid, item);
        unawaited(
          _embedService?.embedInBackground(
            uid: uid,
            garmentId: created.id,
            isSample: created.isSample,
            snapshot: currentSnapshot,
            imageUrl: created.imageUrl,
            enLabel: canKeepMeta ? nextEnLabel : null,
            lifeTags: canKeepMeta ? nextLifeTags : null,
            refreshMetadata: refreshMetadata,
          ),
        );
      }

      return true;
    } on ClosetApiException catch (error) {
      await _rollbackUpload(newlyUploaded);
      _errorMessage = error.message;
      return false;
    } catch (_) {
      await _rollbackUpload(newlyUploaded);
      _errorMessage = 'Không thể lưu món đồ lúc này. Vui lòng thử lại.';
      return false;
    } finally {
      _isSaving = false;
      _safeNotify();
    }
  }

  Future<void> _rollbackUpload(UploadedMedia? uploaded) async {
    if (uploaded == null) return;
    try {
      await _mediaUploadService.deleteMedia(uploaded.publicId);
    } catch (_) {}
  }

  static String _validEditableCategory(String raw) {
    return WardrobeCatalog.editableCategories.contains(raw) ? raw : 'top';
  }

  static int? _parsePrice(String raw) {
    final clean = raw.replaceAll(RegExp(r'[\s.,]'), '');
    if (clean.isEmpty) return null;
    final parsed = int.tryParse(clean);
    return (parsed != null && parsed >= 0) ? parsed : null;
  }

  static String _combineNote(String? prefix, String main) {
    if (prefix == null || prefix.isEmpty) return main;
    return '$prefix $main';
  }

  void _safeNotify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
