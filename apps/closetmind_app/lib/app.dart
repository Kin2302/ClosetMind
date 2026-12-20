import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import 'data/repositories/auth_repository.dart';
import 'data/repositories/fitting_room_repository.dart';
import 'data/repositories/planner_repository.dart';
import 'data/repositories/wardrobe_repository.dart';
import 'data/services/closet_api_client.dart';
import 'data/services/cloudinary_media_service.dart';
import 'data/services/gallery_saver_service.dart';
import 'data/services/garment_embed_service.dart';
import 'data/services/garment_photo_picker.dart';
import 'data/services/garment_recognition_service.dart';
import 'data/services/open_meteo_client.dart';
import 'data/services/outfit_planner_service.dart';
import 'data/services/server_config_store.dart';
import 'data/services/subject_segmentation_service.dart';
import 'data/services/try_on_service.dart';
import 'ui/core/routing/app_router.dart';
import 'ui/core/theme/closet_theme.dart';
import 'ui/features/auth/view_models/auth_view_model.dart';
import 'ui/features/closet/view_models/closet_view_model.dart';
import 'ui/features/fitting_room/view_models/fitting_room_view_model.dart';
import 'ui/features/planner/view_models/planner_view_model.dart';
import 'ui/features/try_on/view_models/try_on_view_model.dart';

class ClosetMindApp extends StatefulWidget {
  const ClosetMindApp({
    super.key,
    required this.authRepository,
    required this.wardrobeRepository,
    this._weatherClient,
    this._apiClient,
    this._mediaUploadService,
    this._recognitionService,
    this._embedService,
    this._segmentationService,
    this._photoPicker,
    this._sampleSeedEmail,
    this._plannerRepository,
    this._plannerService,
    this._tryOnService,
    this._tryOnImageLoader,
    this._gallerySaverService,
    this._fittingRoomRepository,
    this._serverConfigStore,
    this._initialServerBaseUrl,
    this.warmUpServerOnStart = false,
  });

  final AuthRepository authRepository;
  final WardrobeRepository wardrobeRepository;
  final OpenMeteoClient? _weatherClient;
  final ClosetApiClient? _apiClient;
  final MediaUploadService? _mediaUploadService;
  final GarmentRecognitionService? _recognitionService;
  final GarmentEmbedService? _embedService;
  final SubjectSegmentationService? _segmentationService;
  final GarmentPhotoPicker? _photoPicker;
  final String? _sampleSeedEmail;
  final PlannerRepository? _plannerRepository;
  final OutfitPlannerService? _plannerService;
  final TryOnService? _tryOnService;
  final TryOnImageLoader? _tryOnImageLoader;
  final GallerySaverService? _gallerySaverService;
  final FittingRoomRepository? _fittingRoomRepository;
  final ServerConfigStore? _serverConfigStore;
  final String? _initialServerBaseUrl;
  final bool warmUpServerOnStart;

  @override
  State<ClosetMindApp> createState() => _ClosetMindAppState();
}

class _ClosetMindAppState extends State<ClosetMindApp> {
  late final AuthViewModel _authViewModel;
  late final ServerConfigStore _serverConfigStore;
  late final ClosetApiClient _apiClient;
  late final MediaUploadService _mediaUploadService;
  late final GarmentRecognitionService _recognitionService;
  late final GarmentEmbedService _embedService;
  late final SubjectSegmentationService _segmentationService;
  late final GarmentPhotoPicker _photoPicker;
  late final TryOnService _tryOnService;
  late final TryOnImageLoader _tryOnImageLoader;
  late final ClosetViewModel _closetViewModel;
  late final PlannerViewModel _plannerViewModel;
  late final TryOnViewModel _tryOnViewModel;
  late final FittingRoomViewModel _fittingRoomViewModel;
  late final GoRouter _router;
  String? _boundUid;

  @override
  void initState() {
    super.initState();
    _authViewModel = AuthViewModel(
      authRepository: widget.authRepository,
      onBeforeSignOut: _detachAllRealtime,
      onSignOutFailed: _syncWardrobeUser,
    );
    _serverConfigStore =
        widget._serverConfigStore ?? InMemoryServerConfigStore();
    _apiClient =
        widget._apiClient ??
        ClosetApiClient(
          getIdToken: widget.authRepository.getIdToken,
          initialOverrideUrl: widget._initialServerBaseUrl,
        );
    _mediaUploadService =
        widget._mediaUploadService ??
        CloudinaryMediaService(apiClient: _apiClient);
    _recognitionService =
        widget._recognitionService ??
        ApiGarmentRecognitionService(apiClient: _apiClient);
    _embedService =
        widget._embedService ??
        ApiGarmentEmbedService(
          apiClient: _apiClient,
          wardrobeRepository: widget.wardrobeRepository,
        );
    _segmentationService =
        widget._segmentationService ??
        const MlKitSubjectSegmentationService();
    _photoPicker = widget._photoPicker ?? DeviceGarmentPhotoPicker();
    _tryOnService =
        widget._tryOnService ?? ApiTryOnService(apiClient: _apiClient);
    _tryOnImageLoader =
        widget._tryOnImageLoader ?? DefaultTryOnImageLoader();
    _closetViewModel = ClosetViewModel(
      wardrobeRepository: widget.wardrobeRepository,
      weatherClient: widget._weatherClient ?? OpenMeteoClient(),
      mediaUploadService: _mediaUploadService,
      embedService: _embedService,
      sampleSeedEmail: widget._sampleSeedEmail,
    );
    _plannerViewModel = PlannerViewModel(
      repository: widget._plannerRepository ?? FirestorePlannerRepository(),
      service:
          widget._plannerService ?? ApiOutfitPlannerService(apiClient: _apiClient),
    );
    final gallerySaver =
        widget._gallerySaverService ?? MethodChannelGallerySaverService();
    _tryOnViewModel = TryOnViewModel(
      tryOnService: _tryOnService,
      imageLoader: _tryOnImageLoader,
      photoPicker: _photoPicker,
      recognitionService: _recognitionService,
      gallerySaver: gallerySaver,
    );
    _fittingRoomViewModel = FittingRoomViewModel(
      repository: widget._fittingRoomRepository ?? FirestoreFittingRoomRepository(),
      tryOnService: _tryOnService,
      imageLoader: _tryOnImageLoader,
      mediaUploadService: _mediaUploadService,
      photoPicker: _photoPicker,
      gallerySaver: gallerySaver,
    );
    _router = buildAppRouter(_authViewModel, _fittingRoomViewModel);

    _boundUid = _authViewModel.user?.uid;
    _closetViewModel.bindUser(_boundUid);
    _plannerViewModel.bindUser(_boundUid);
    _tryOnViewModel.bindUser(_boundUid);
    _fittingRoomViewModel.bindUser(_authViewModel.user);
    _authViewModel.addListener(_syncWardrobeUser);
    _closetViewModel.addListener(_syncWardrobeItems);
    _plannerViewModel.addListener(_syncWeatherCity);
    if (widget.warmUpServerOnStart) {
      unawaited(_apiClient.warmUp());
    }
  }

  Future<void> _detachAllRealtime() {
    _embedService.cancelAll();
    return Future.wait([
      _closetViewModel.detachRealtime(),
      _plannerViewModel.detachRealtime(),
      _fittingRoomViewModel.detachRealtime(),
    ]);
  }

  void _syncWardrobeUser() {
    final user = _authViewModel.user;
    final uid = user?.uid;
    if (uid != _boundUid) {
      _embedService.cancelAll();
      _boundUid = uid;
    }
    _closetViewModel.bindUser(uid);
    _plannerViewModel.bindUser(uid);
    _tryOnViewModel.bindUser(uid);
    _fittingRoomViewModel.bindUser(user);
    if (widget.warmUpServerOnStart && user != null) {
      unawaited(_apiClient.warmUp());
    }
  }

  void _syncWardrobeItems() {
    _plannerViewModel.updateItems(_closetViewModel.items);
    _tryOnViewModel.updateItems(_closetViewModel.items);
    _fittingRoomViewModel.updateLocalItems(_closetViewModel.items);
  }

  /// Thành phố chọn ở Lịch tuần cũng quyết định thời tiết hiển thị ở Tủ đồ.
  void _syncWeatherCity() =>
      _closetViewModel.setWeatherCity(_plannerViewModel.memory.cityId);

  @override
  void dispose() {
    _embedService.cancelAll();
    _authViewModel.removeListener(_syncWardrobeUser);
    _closetViewModel.removeListener(_syncWardrobeItems);
    _plannerViewModel.removeListener(_syncWeatherCity);
    _router.dispose();
    _fittingRoomViewModel.dispose();
    _tryOnViewModel.dispose();
    _plannerViewModel.dispose();
    _closetViewModel.dispose();
    _authViewModel.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        Provider<WardrobeRepository>.value(value: widget.wardrobeRepository),
        Provider<ServerConfigStore>.value(value: _serverConfigStore),
        Provider<ClosetApiClient>.value(value: _apiClient),
        Provider<MediaUploadService>.value(value: _mediaUploadService),
        Provider<GarmentRecognitionService>.value(value: _recognitionService),
        Provider<GarmentEmbedService>.value(value: _embedService),
        Provider<SubjectSegmentationService>.value(value: _segmentationService),
        Provider<GarmentPhotoPicker>.value(value: _photoPicker),
        ChangeNotifierProvider<AuthViewModel>.value(value: _authViewModel),
        ChangeNotifierProvider<ClosetViewModel>.value(value: _closetViewModel),
        ChangeNotifierProvider<PlannerViewModel>.value(value: _plannerViewModel),
        ChangeNotifierProvider<TryOnViewModel>.value(value: _tryOnViewModel),
        ChangeNotifierProvider<FittingRoomViewModel>.value(
          value: _fittingRoomViewModel,
        ),
      ],
      child: MaterialApp.router(
        title: 'ClosetMind',
        debugShowCheckedModeBanner: false,
        theme: ClosetTheme.light(),
        routerConfig: _router,
      ),
    );
  }
}
