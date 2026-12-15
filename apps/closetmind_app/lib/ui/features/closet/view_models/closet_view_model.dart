import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../../data/repositories/wardrobe_repository.dart';
import '../../../../data/seed/sample_garments_seed.dart';
import '../../../../data/services/cloudinary_media_service.dart';
import '../../../../data/services/garment_embed_service.dart';
import '../../../../data/services/open_meteo_client.dart';
import '../../../../domain/models/garment_item.dart';
import '../../../../domain/models/planner_models.dart';
import '../../../../domain/models/wardrobe_catalog.dart';
import '../../../../domain/models/weather_snapshot.dart';

class ClosetViewModel extends ChangeNotifier {
  ClosetViewModel({
    required this._wardrobeRepository,
    required this._weatherClient,
    this._mediaUploadService,
    this._embedService,
    String? sampleSeedEmail,
  }) : _sampleSeedEmail = (sampleSeedEmail ??
               const String.fromEnvironment('SAMPLE_SEED_EMAIL'))
           .trim()
           .toLowerCase();

  final WardrobeRepository _wardrobeRepository;
  final OpenMeteoClient _weatherClient;
  final MediaUploadService? _mediaUploadService;
  final GarmentEmbedService? _embedService;
  final String _sampleSeedEmail;

  StreamSubscription<List<GarmentItem>>? _garmentsSub;
  String? _boundUid;
  String _weatherCityId = PlannerCatalog.defaultCityId;

  List<GarmentItem> _items = const [];
  List<GarmentItem> get items => _items;

  String _selectedCategory = WardrobeCatalog.allCategory;
  String get selectedCategory => _selectedCategory;

  String _searchQuery = '';
  String get searchQuery => _searchQuery;

  WeatherSnapshot? _weather;
  WeatherSnapshot? get weather => _weather;

  bool _isLoading = false;
  bool get isLoading => _isLoading;

  bool _isMutating = false;
  bool get isMutating => _isMutating;

  String? _errorMessage;
  String? get errorMessage => _errorMessage;

  bool get hasSampleItems => _items.any((item) => item.isSample);

  SampleWardrobePack? get loadedSamplePack => detectLoadedSamplePack(_items);

  /// Allows any signed-in account by default (for demo/judges on empty wardrobe),
  /// or restricts to `SAMPLE_SEED_EMAIL` when explicitly configured via `--dart-define`.
  bool canSeedSampleFor(String? email) {
    final clean = email?.trim().toLowerCase() ?? '';
    if (clean.isEmpty) return false;
    if (_sampleSeedEmail.isEmpty) return true;
    return clean == _sampleSeedEmail;
  }

  int get totalItemCount => _items.length;

  List<GarmentItem> get filteredItems {
    final query = _searchQuery.trim().toLowerCase();
    return _items
        .where((item) {
          if (_selectedCategory != WardrobeCatalog.allCategory &&
              item.category != _selectedCategory) {
            return false;
          }
          if (query.isEmpty) return true;
          if (item.name.toLowerCase().contains(query)) return true;
          if (item.subcategory?.toLowerCase().contains(query) ?? false) {
            return true;
          }
          if (WardrobeCatalog.categoryLabel(
            item.category,
          ).toLowerCase().contains(query)) {
            return true;
          }
          for (final color in item.colors) {
            if (WardrobeCatalog.colorLabel(
              color,
            ).toLowerCase().contains(query)) {
              return true;
            }
          }
          for (final tag in item.styleTags) {
            if (tag.toLowerCase().contains(query)) return true;
          }
          return false;
        })
        .toList(growable: false);
  }

  GarmentItem? itemById(String id) {
    for (final item in _items) {
      if (item.id == id) return item;
    }
    return null;
  }

  Future<void> detachRealtime() async {
    final sub = _garmentsSub;
    _garmentsSub = null;
    await sub?.cancel();
  }

  void bindUser(String? uid) {
    if (_boundUid == uid && (uid == null || _garmentsSub != null)) return;
    _boundUid = uid;
    unawaited(detachRealtime());
    _errorMessage = null;

    if (uid == null) {
      _items = const [];
      _isLoading = false;
      notifyListeners();
      return;
    }

    _isLoading = true;
    notifyListeners();

    _garmentsSub = _wardrobeRepository
        .watchGarments(uid)
        .listen(
          (list) {
            _items = list;
            _isLoading = false;
            _errorMessage = null;
            notifyListeners();
          },
          onError: (_) {
            _isLoading = false;
            _errorMessage =
                'Không thể tải tủ đồ từ máy chủ. Vui lòng kiểm tra kết nối mạng.';
            notifyListeners();
          },
        );

    unawaited(refreshWeather());
  }

  Future<void> refreshWeather() async {
    final city = PlannerCatalog.cityById(_weatherCityId);
    if (city == null) return;
    final snapshot = await _weatherClient.fetchCurrent(
      latitude: city.latitude,
      longitude: city.longitude,
    );
    if (_boundUid == null || city.id != _weatherCityId) return;
    _weather = snapshot;
    notifyListeners();
  }

  /// Đổi thành phố thời tiết; id "none" ẩn viên thuốc thời tiết.
  Future<void> setWeatherCity(String cityId) async {
    if (cityId == _weatherCityId) return;
    _weatherCityId = cityId;
    if (PlannerCatalog.cityById(cityId) == null) {
      _weather = null;
      notifyListeners();
      return;
    }
    await refreshWeather();
  }

  void setCategory(String category) {
    if (_selectedCategory == category) return;
    _selectedCategory = category;
    notifyListeners();
  }

  void setSearchQuery(String value) {
    if (_searchQuery == value) return;
    _searchQuery = value;
    notifyListeners();
  }

  void resetFilters() {
    if (_selectedCategory == WardrobeCatalog.allCategory &&
        _searchQuery.isEmpty) {
      return;
    }
    _selectedCategory = WardrobeCatalog.allCategory;
    _searchQuery = '';
    notifyListeners();
  }

  Future<bool> seedSampleWardrobe({
    SampleWardrobePack pack = SampleWardrobePack.women,
  }) => _runMutation(
    (uid) => _wardrobeRepository.seedSampleGarments(uid, pack: pack),
    failureMessage: 'Không thể nạp tủ đồ mẫu lúc này. Vui lòng thử lại.',
  );

  Future<bool> clearSampleWardrobe() => _runMutation(
    (uid) => _wardrobeRepository.clearSampleGarments(uid),
    failureMessage: 'Không thể xóa tủ đồ mẫu lúc này. Vui lòng thử lại.',
  );

  Future<bool> toggleFavorite(GarmentItem item) => _runMutation(
    (uid) => _wardrobeRepository.setFavorite(uid, item.id, !item.isFavorite),
    failureMessage: 'Không thể cập nhật yêu thích lúc này.',
  );

  Future<bool> markWornToday(GarmentItem item) => _runMutation(
    (uid) => _wardrobeRepository.markWornToday(uid, item),
    failureMessage: 'Không thể ghi nhận lượt mặc hôm nay.',
  );

  Future<bool> deleteGarment(GarmentItem item) async {
    _embedService?.cancelPending(item.id);
    final deleted = await _runMutation(
      (uid) => _wardrobeRepository.deleteGarment(uid, item.id),
      failureMessage: 'Không thể xóa món đồ này lúc này.',
    );
    if (!deleted) return false;

    final publicId = item.imagePublicId?.trim();
    if (!item.isSample &&
        publicId != null &&
        publicId.isNotEmpty &&
        _mediaUploadService != null) {
      // Best-effort cleanup so transient storage errors never block wardrobe UX.
      try {
        await _mediaUploadService.deleteMedia(publicId);
      } catch (_) {}
    }
    return true;
  }

  void clearError() {
    if (_errorMessage == null) return;
    _errorMessage = null;
    notifyListeners();
  }

  Future<bool> _runMutation(
    Future<void> Function(String uid) action, {
    required String failureMessage,
  }) async {
    final uid = _boundUid;
    if (uid == null) return false;

    _isMutating = true;
    _errorMessage = null;
    notifyListeners();
    try {
      await action(uid);
      return true;
    } catch (_) {
      _errorMessage = failureMessage;
      return false;
    } finally {
      _isMutating = false;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _garmentsSub?.cancel();
    super.dispose();
  }
}
