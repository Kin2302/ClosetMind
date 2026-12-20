import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:closetmind_app/data/repositories/auth_repository.dart';
import 'package:closetmind_app/data/repositories/fitting_room_repository.dart';
import 'package:closetmind_app/data/repositories/planner_repository.dart';
import 'package:closetmind_app/data/repositories/wardrobe_repository.dart';
import 'package:closetmind_app/data/seed/sample_garments_seed.dart';
import 'package:closetmind_app/data/services/closet_api_client.dart';
import 'package:closetmind_app/data/services/cloudinary_media_service.dart';
import 'package:closetmind_app/data/services/garment_embed_service.dart';
import 'package:closetmind_app/data/services/garment_photo_picker.dart';
import 'package:closetmind_app/data/services/garment_recognition_service.dart';
import 'package:closetmind_app/data/services/open_meteo_client.dart';
import 'package:closetmind_app/data/services/outfit_planner_service.dart';
import 'package:closetmind_app/data/services/subject_segmentation_service.dart';
import 'package:closetmind_app/data/services/try_on_service.dart';
import 'package:closetmind_app/domain/models/fashion_ai_models.dart';
import 'package:closetmind_app/domain/models/fitting_room_models.dart';
import 'package:closetmind_app/domain/models/garment_item.dart';
import 'package:closetmind_app/domain/models/garment_recognition_result.dart';
import 'package:closetmind_app/domain/models/planner_models.dart';
import 'package:closetmind_app/domain/models/travel_packing_models.dart';
import 'package:closetmind_app/domain/models/weather_snapshot.dart';
import 'package:http_parser/http_parser.dart';

/// Valid 1x1 transparent PNG bytes so Image.memory renders cleanly in widget tests.
final Uint8List kTestPngBytes = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=',
);

class FakeAuthRepository implements AuthRepository {
  FakeAuthRepository({AppUser? initialUser}) : _currentUser = initialUser;

  final _controller = StreamController<AppUser?>.broadcast();
  AppUser? _currentUser;

  String? failGoogleWith;
  String? failEmailWith;
  int googleSignInCalls = 0;

  @override
  AppUser? get currentUser => _currentUser;

  @override
  Stream<AppUser?> authStateChanges() async* {
    yield _currentUser;
    yield* _controller.stream;
  }

  @override
  Future<String?> getIdToken() async =>
      _currentUser != null ? 'fake-firebase-id-token' : null;

  @override
  Future<AppUser> signInWithGoogle() async {
    googleSignInCalls++;
    if (failGoogleWith != null) {
      throw AuthFailure(failGoogleWith!);
    }
    _currentUser = const AppUser(
      uid: 'uid-google-1',
      email: 'minh@closetmind.vn',
      displayName: 'Nguyễn Minh',
    );
    _controller.add(_currentUser);
    return _currentUser!;
  }

  @override
  Future<AppUser> signInWithEmail({
    required String email,
    required String password,
  }) async {
    if (failEmailWith != null) {
      throw AuthFailure(failEmailWith!);
    }
    _currentUser = AppUser(
      uid: 'uid-email-1',
      email: email.trim(),
      displayName: 'An',
    );
    _controller.add(_currentUser);
    return _currentUser!;
  }

  @override
  Future<AppUser> registerWithEmail({
    required String email,
    required String password,
    String? displayName,
  }) async {
    if (failEmailWith != null) {
      throw AuthFailure(failEmailWith!);
    }
    _currentUser = AppUser(
      uid: 'uid-register-1',
      email: email.trim(),
      displayName: displayName?.trim(),
    );
    _controller.add(_currentUser);
    return _currentUser!;
  }

  @override
  Future<void> signOut() async {
    _currentUser = null;
    _controller.add(null);
  }

  void dispose() {
    _controller.close();
  }
}

class InMemoryWardrobeRepository implements WardrobeRepository {
  InMemoryWardrobeRepository({List<GarmentItem>? initialItems})
    : _items = List<GarmentItem>.from(initialItems ?? const []);

  final _controller = StreamController<List<GarmentItem>>.broadcast();
  final List<GarmentItem> _items;
  bool shouldFailMutation = false;
  int _nextId = 1;

  List<GarmentItem> get snapshot => List<GarmentItem>.unmodifiable(_items);

  void _emit() {
    if (!_controller.isClosed) {
      _controller.add(List<GarmentItem>.unmodifiable(_items));
    }
  }

  @override
  Stream<List<GarmentItem>> watchGarments(String uid) async* {
    yield List<GarmentItem>.unmodifiable(_items);
    yield* _controller.stream;
  }

  @override
  Future<GarmentItem> createGarment(String uid, GarmentItem item) async {
    if (shouldFailMutation) throw Exception('Create failed');
    final now = DateTime.now();
    final id = item.id.isEmpty ? 'item-${_nextId++}' : item.id;
    final saved = item.copyWith(id: id, createdAt: now, updatedAt: now);
    _items.insert(0, saved);
    _emit();
    return saved;
  }

  @override
  Future<void> updateGarment(
    String uid,
    GarmentItem item, {
    bool clearEmbedding = false,
    bool updateHiddenMetadata = false,
  }) async {
    if (shouldFailMutation) throw Exception('Update failed');
    final idx = _items.indexWhere((e) => e.id == item.id);
    if (idx == -1) return;
    var next = item.copyWith(updatedAt: DateTime.now());
    if (clearEmbedding) {
      next = next.copyWith(clearEmbedding: true, clearHiddenMetadata: true);
    } else if (updateHiddenMetadata) {
      next = next.copyWith(clearEmbedding: true);
    }
    _items[idx] = next;
    _emit();
  }

  @override
  Future<void> updateGarmentEmbedding(
    String uid,
    String garmentId,
    GarmentEmbeddingPatch patch,
  ) async {
    final idx = _items.indexWhere((e) => e.id == garmentId);
    if (idx == -1) return;
    _items[idx] = _items[idx].copyWith(
      enLabel: patch.enLabel,
      lifeTags: patch.lifeTags,
      embeddingInt8Base64: patch.embeddingInt8Base64,
      scale: patch.scale,
      embeddingModelVersion: patch.embeddingModelVersion,
      updatedAt: DateTime.now(),
    );
    _emit();
  }

  @override
  Future<void> seedSampleGarments(
    String uid, {
    SampleWardrobePack pack = SampleWardrobePack.women,
  }) async {
    if (shouldFailMutation) throw Exception('Seed failed');
    final samples = buildSampleGarments(pack: pack);
    final nextIds = samples.map((e) => e.id).toSet();
    _items.removeWhere((item) => item.isSample && !nextIds.contains(item.id));
    final existingIds = _items.map((e) => e.id).toSet();
    for (final sample in samples) {
      if (!existingIds.contains(sample.id)) {
        _items.add(sample);
      }
    }
    _emit();
  }

  @override
  Future<void> clearSampleGarments(String uid) async {
    if (shouldFailMutation) throw Exception('Clear failed');
    _items.removeWhere((item) => item.isSample);
    _emit();
  }

  @override
  Future<void> setFavorite(
    String uid,
    String garmentId,
    bool isFavorite,
  ) async {
    if (shouldFailMutation) throw Exception('Favorite failed');
    final idx = _items.indexWhere((e) => e.id == garmentId);
    if (idx == -1) return;
    _items[idx] = _items[idx].copyWith(isFavorite: isFavorite);
    _emit();
  }

  @override
  Future<void> markWornToday(String uid, GarmentItem item) async {
    if (shouldFailMutation) throw Exception('Wear failed');
    final idx = _items.indexWhere((e) => e.id == item.id);
    if (idx == -1) return;
    final now = DateTime.now();
    _items[idx] = _items[idx].copyWith(
      wearCount: _items[idx].wearCount + 1,
      lastWornAt: now,
      updatedAt: now,
    );
    _emit();
  }

  @override
  Future<void> deleteGarment(String uid, String garmentId) async {
    if (shouldFailMutation) throw Exception('Delete failed');
    _items.removeWhere((e) => e.id == garmentId);
    _emit();
  }

  void dispose() {
    _controller.close();
  }
}

class FakeWeatherClient extends OpenMeteoClient {
  FakeWeatherClient({this.snapshot});

  final WeatherSnapshot? snapshot;

  @override
  Future<WeatherSnapshot?> fetchCurrent({
    double latitude = 10.7769,
    double longitude = 106.7009,
  }) async {
    return snapshot;
  }
}

class FakeMediaUploadService implements MediaUploadService {
  FakeMediaUploadService({
    this.failUploadWith,
    this.nextPublicId = 'closetmind/uid-test/garments/uploaded-1',
    this.nextSecureUrl =
        'https://res.cloudinary.com/demo/image/upload/v1/garment.png',
  });

  ClosetApiException? failUploadWith;
  String nextPublicId;
  String nextSecureUrl;

  final List<String> uploadedFilenames = [];
  final List<MediaType> uploadedContentTypes = [];
  final List<String> uploadedPurposes = [];
  final List<String> deletedPublicIds = [];

  @override
  Future<UploadedMedia> uploadGarmentImage({
    required Uint8List bytes,
    required String filename,
    required MediaType contentType,
  }) async {
    if (failUploadWith != null) throw failUploadWith!;
    uploadedPurposes.add('garments');
    uploadedFilenames.add(filename);
    uploadedContentTypes.add(contentType);
    return UploadedMedia(secureUrl: nextSecureUrl, publicId: nextPublicId);
  }

  @override
  Future<UploadedMedia> uploadTryOnResult({
    required Uint8List bytes,
    required String filename,
    required MediaType contentType,
  }) async {
    if (failUploadWith != null) throw failUploadWith!;
    uploadedPurposes.add('tryon-results');
    uploadedFilenames.add(filename);
    uploadedContentTypes.add(contentType);
    return UploadedMedia(
      secureUrl: nextSecureUrl,
      publicId: 'closetmind/uid-test/tryon-results/${uploadedPurposes.length}',
    );
  }

  @override
  Future<bool> deleteMedia(String publicId) async {
    deletedPublicIds.add(publicId);
    return true;
  }
}

class FakeGarmentRecognitionService implements GarmentRecognitionService {
  FakeGarmentRecognitionService({this.nextResult, this.failWith});

  GarmentRecognitionResult? nextResult;
  Object? failWith;
  final List<String> receivedFilenames = [];

  @override
  Future<GarmentRecognitionResult> recognize({
    required Uint8List bytes,
    required String filename,
    required MediaType contentType,
  }) async {
    receivedFilenames.add(filename);
    if (failWith != null) throw failWith!;
    return nextResult ??
        const GarmentRecognitionResult(
          imageStatus: 'single',
          name: 'Áo sơ mi linen trắng',
          category: 'top',
          subcategory: 'Áo sơ mi',
          colors: ['white', 'beige'],
          pattern: 'solid',
          fit: 'relaxed',
          details: ['Cổ đức', 'Tay dài'],
          styleTags: ['Tối giản', 'Thanh lịch'],
          formality: 'smart_casual',
          weatherWeight: 'light',
        );
  }
}

class FakeSubjectSegmentationService implements SubjectSegmentationService {
  FakeSubjectSegmentationService({this.cutoutBytes});

  Uint8List? cutoutBytes;
  int calls = 0;

  @override
  Future<Uint8List?> removeBackground(String imagePath) async {
    calls++;
    return cutoutBytes;
  }
}

class FakeGarmentPhotoPicker implements GarmentPhotoPicker {
  FakeGarmentPhotoPicker({this.nextPhoto});

  PickedPhoto? nextPhoto;
  PhotoSource? lastSource;

  @override
  Future<PickedPhoto?> pick(PhotoSource source) async {
    lastSource = source;
    return nextPhoto ??
        PickedPhoto(
          path: '/tmp/picked_garment.jpg',
          bytes: kTestPngBytes,
          filename: 'picked_garment.jpg',
          contentType: MediaType('image', 'jpeg'),
        );
  }
}

class InMemoryPlannerRepository implements PlannerRepository {
  InMemoryPlannerRepository({
    this.memory = const StyleMemory(),
    this.plan,
    this.packingPlan,
  });

  StyleMemory memory;
  WeeklyPlan? plan;
  TravelPackingPlan? packingPlan;
  final _memoryCtrl = StreamController<StyleMemory>.broadcast();
  final _planCtrl = StreamController<WeeklyPlan?>.broadcast();
  final _packingCtrl = StreamController<TravelPackingPlan?>.broadcast();
  bool failCommit = false;
  bool failSavePlan = false;
  bool failPackingMutation = false;
  int savePlanCalls = 0;
  int savePackingCalls = 0;
  final List<({List<String> garmentIds, StyleMemory memory, WeeklyPlan? plan})>
  commits = [];

  void pushStyleMemory(StyleMemory value) {
    memory = value;
    if (!_memoryCtrl.isClosed) {
      _memoryCtrl.add(value);
    }
  }

  void pushPlan(WeeklyPlan? value) {
    plan = value;
    if (!_planCtrl.isClosed) {
      _planCtrl.add(value);
    }
  }

  void pushPackingPlan(TravelPackingPlan? value) {
    packingPlan = value;
    if (!_packingCtrl.isClosed) {
      _packingCtrl.add(value);
    }
  }

  @override
  Stream<StyleMemory> watchStyleMemory(String uid) => Stream.multi((controller) {
    controller.add(memory);
    final sub = _memoryCtrl.stream.listen(
      controller.add,
      onError: controller.addError,
      onDone: controller.close,
    );
    controller.onCancel = sub.cancel;
  });

  @override
  Future<StyleMemory> loadStyleMemory(String uid) async => memory;

  @override
  Future<void> saveStyleMemory(String uid, StyleMemory value) async {
    memory = value;
    if (!_memoryCtrl.isClosed) _memoryCtrl.add(value);
  }

  @override
  Stream<WeeklyPlan?> watchPlan(String uid) => Stream.multi((controller) {
    controller.add(plan);
    final sub = _planCtrl.stream.listen(
      controller.add,
      onError: controller.addError,
      onDone: controller.close,
    );
    controller.onCancel = sub.cancel;
  });

  @override
  Future<WeeklyPlan?> loadPlan(String uid) async => plan;

  @override
  Future<void> savePlan(String uid, WeeklyPlan value) async {
    savePlanCalls++;
    if (failSavePlan) throw Exception('Save plan failed');
    plan = value;
    if (!_planCtrl.isClosed) _planCtrl.add(value);
  }

  @override
  Future<void> commitWorn(
    String uid, {
    required List<String> garmentIds,
    required StyleMemory memory,
    WeeklyPlan? plan,
  }) async {
    if (failCommit) throw Exception('Commit failed');
    commits.add((garmentIds: garmentIds, memory: memory, plan: plan));
    this.memory = memory;
    if (!_memoryCtrl.isClosed) _memoryCtrl.add(memory);
    if (plan != null) {
      this.plan = plan;
      if (!_planCtrl.isClosed) _planCtrl.add(plan);
    }
  }

  @override
  Stream<TravelPackingPlan?> watchPackingPlan(String uid) async* {
    yield packingPlan;
    yield* _packingCtrl.stream;
  }

  @override
  Future<void> savePackingPlan(String uid, TravelPackingPlan plan) async {
    savePackingCalls++;
    if (failPackingMutation) throw Exception('Save packing failed');
    packingPlan = plan;
    if (!_packingCtrl.isClosed) _packingCtrl.add(plan);
  }

  @override
  Future<void> updatePackingCheckedItems(
    String uid,
    List<String> checkedItemIds,
  ) async {
    if (failPackingMutation) throw Exception('Update checked failed');
    if (packingPlan == null) return;
    packingPlan = packingPlan!.copyWith(
      checkedItemIds: List<String>.from(checkedItemIds),
    );
    if (!_packingCtrl.isClosed) _packingCtrl.add(packingPlan);
  }

  @override
  Future<void> deletePackingPlan(String uid) async {
    if (failPackingMutation) throw Exception('Delete packing failed');
    packingPlan = null;
    if (!_packingCtrl.isClosed) _packingCtrl.add(null);
  }

  void dispose() {
    _packingCtrl.close();
  }
}

class FakeOutfitPlannerService implements OutfitPlannerService {
  /// Bộ đồ trả về luân phiên cho từng ngày của lịch tuần.
  List<List<String>> weekOutfits = [
    ['sample_top_white_tee', 'sample_pants_black_trousers', 'sample_shoes_white_sneakers'],
    ['sample_top_cream_shirt', 'sample_pants_beige_chinos'],
  ];
  OutfitLook? swapResult;
  String weekStatus = 'ok';
  String swapStatus = 'ok';
  String suggestStatus = 'ok';
  String travelStatus = 'ok';
  String travelSwapStatus = 'ok';
  List<String> understood = const [];
  List<MissingItemAlert> missingItems = const [];
  List<OutfitLook> suggestOutfits = const [
    OutfitLook(
      itemIds: ['sample_dress_olive_midi', 'sample_shoes_white_sneakers'],
      explanation: 'Váy xanh rêu nhẹ nhàng, hợp trời nóng.',
      styleBadges: ['Thanh lịch'],
    ),
  ];
  Object? generateFailure;
  Object? suggestFailure;
  Object? travelGenerateFailure;
  Object? travelSwapFailure;
  WeeklyDayPlan? travelSwapResult;
  final List<({String destination, List<WeeklyDayRequest> days, List<String> concepts, String? userNeeds})>
  travelPackCalls = [];
  final List<({String destination, int dayIndex})> travelSwapCalls = [];

  PlannerContext? lastContext;
  List<WeeklyDayRequest>? lastDays;
  final List<({List<String> current, List<List<String>> excluded, List<String>? previous, List<String>? next})>
  swapCalls = [];
  final List<({String occasion, List<String> anchorItemIds, List<List<String>> excluded, String preferences})>
  suggestCalls = [];

  @override
  Future<
    ({
      List<WeeklyDayPlan> days,
      String status,
      String? notice,
      List<String> understood,
      List<MissingItemAlert> missingItems,
    })
  >
  generateWeek({
    required PlannerContext context,
    required List<WeeklyDayRequest> days,
  }) async {
    if (generateFailure != null) throw generateFailure!;
    lastContext = context;
    lastDays = days;
    return (
      days: [
        for (var i = 0; i < days.length; i++)
          WeeklyDayPlan(
            date: dateKey(days[i].date),
            occasion: days[i].occasion,
            note: days[i].note,
            look: OutfitLook(
              itemIds: weekOutfits[i % weekOutfits.length],
              explanation: 'Phối ngày ${i + 1} gọn gàng, dễ mặc.',
              styleBadges: const ['Tối giản'],
            ),
            weather: const DailyWeather(
              tempMinC: 26,
              tempMaxC: 33,
              conditionCode: 'rain',
              conditionVi: 'Có mưa',
            ),
          ),
      ],
      status: weekStatus,
      notice: null,
      understood: understood,
      missingItems: missingItems,
    );
  }

  @override
  Future<
    ({
      WeeklyDayPlan? day,
      String status,
      String? notice,
      List<String> understood,
      List<MissingItemAlert> missingItems,
    })
  >
  swapDay({
    required PlannerContext context,
    required WeeklyDayPlan target,
    required List<List<String>> excluded,
    List<String>? previousDayItemIds,
    List<String>? nextDayItemIds,
  }) async {
    swapCalls.add((
      current: target.itemIds,
      excluded: excluded,
      previous: previousDayItemIds,
      next: nextDayItemIds,
    ));
    final result = swapResult;
    if (result == null) {
      return (
        day: null,
        status: 'exhausted',
        notice: 'Không còn bộ mới phù hợp cho ngày này.',
        understood: understood,
        missingItems: missingItems,
      );
    }
    return (
      day: target.copyWith(look: result),
      status: swapStatus,
      notice: null,
      understood: understood,
      missingItems: missingItems,
    );
  }

  @override
  Future<
    ({
      List<OutfitLook> outfits,
      String status,
      String? notice,
      List<String> understood,
      List<MissingItemAlert> missingItems,
    })
  >
  suggest({
    required PlannerContext context,
    required String occasion,
    required String preferences,
    List<String> anchorItemIds = const [],
    required List<List<String>> excluded,
  }) async {
    suggestCalls.add((
      occasion: occasion,
      anchorItemIds: anchorItemIds,
      excluded: excluded,
      preferences: preferences,
    ));
    if (suggestFailure != null) throw suggestFailure!;
    return (
      outfits: suggestOutfits,
      status: suggestStatus,
      notice: null,
      understood: understood,
      missingItems: missingItems,
    );
  }

  @override
  Future<
    ({
      TravelPackingPlan plan,
      String status,
      List<String> understood,
      List<MissingItemAlert> missingItems,
    })
  >
  generateTravelPack({
    required PlannerContext context,
    required String destination,
    required List<WeeklyDayRequest> days,
    required List<String> concepts,
    String? userNeeds,
    String packingMode = kDefaultPackingMode,
  }) async {
    travelPackCalls.add((
      destination: destination,
      days: days,
      concepts: concepts,
      userNeeds: userNeeds,
    ));
    if (travelGenerateFailure != null) throw travelGenerateFailure!;
    final planDays = [
      for (var i = 0; i < days.length; i++)
        WeeklyDayPlan(
          date: dateKey(days[i].date),
          occasion: days[i].occasion,
          note: days[i].note,
          look: OutfitLook(
            itemIds: weekOutfits[i % weekOutfits.length],
            explanation: 'Phối du lịch ngày ${i + 1} cho $destination.',
            styleBadges: const ['Gọn nhẹ'],
          ),
          weather: const DailyWeather(
            tempMinC: 18,
            tempMaxC: 24,
            conditionCode: 'partly_cloudy',
            conditionVi: 'Mát mẻ',
          ),
        ),
    ];
    final itemsById = {for (final item in context.items) item.id: item};
    final stats = recomputePackingStats(
      days: planDays,
      checkedItemIds: const [],
      itemsById: itemsById,
    );
    final plan = TravelPackingPlan(
      destination: destination,
      country: 'Việt Nam',
      latitude: 11.9404,
      longitude: 108.4583,
      vibeSummary: 'Khí hậu mát mẻ tại $destination, hợp đồ layer nhẹ.',
      dressEtiquette: 'Trang phục lịch sự khi vào đền chùa.',
      usedLiveSearch: true,
      sources: const [
        DestinationSource(
          title: 'Cẩm nang thời tiết',
          url: 'https://example.com/guide',
        ),
      ],
      concepts: concepts,
      userNeeds: userNeeds,
      days: planDays,
      packedItemIds: stats.packedItemIds,
      checkedItemIds: const [],
      totalOutfitSlots: stats.totalOutfitSlots,
      savedItemCount: stats.savedItemCount,
      packingTips: const ['Mang thêm áo khoác mỏng cho buổi tối.'],
      agentSteps: const [
        AgentStepTrace(
          toolName: 'search_destination_context',
          titleVi: 'Tìm hiểu điểm đến',
          summaryVi: 'Đã tra cứu khí hậu & văn hóa mặc.',
          status: 'ok',
          latencyMs: 120,
        ),
      ],
      packingMode: packingMode,
      createdAt: DateTime.now(),
    );
    return (
      plan: plan,
      status: travelStatus,
      understood: understood,
      missingItems: missingItems,
    );
  }

  @override
  Future<
    ({
      WeeklyDayPlan? day,
      List<AgentStepTrace> agentSteps,
      String status,
      String? notice,
      List<String> understood,
      List<MissingItemAlert> missingItems,
    })
  >
  swapTravelDay({
    required PlannerContext context,
    required TravelPackingPlan plan,
    required int dayIndex,
  }) async {
    travelSwapCalls.add((destination: plan.destination, dayIndex: dayIndex));
    if (travelSwapFailure != null) throw travelSwapFailure!;
    if (travelSwapResult != null) {
      return (
        day: travelSwapResult,
        agentSteps: const <AgentStepTrace>[],
        status: travelSwapStatus,
        notice: null,
        understood: understood,
        missingItems: missingItems,
      );
    }
    if (swapResult != null) {
      return (
        day: plan.days[dayIndex].copyWith(look: swapResult),
        agentSteps: const <AgentStepTrace>[],
        status: travelSwapStatus,
        notice: null,
        understood: understood,
        missingItems: missingItems,
      );
    }
    return (
      day: null,
      agentSteps: const <AgentStepTrace>[],
      status: 'exhausted',
      notice: 'Không còn bộ mới phù hợp cho ngày này.',
      understood: understood,
      missingItems: missingItems,
    );
  }
}

class FakeGarmentEmbedService implements GarmentEmbedService {
  final List<
    ({
      String uid,
      String garmentId,
      GarmentSemanticSnapshot snapshot,
      String? imageUrl,
      bool isSample,
      String? enLabel,
      List<String>? lifeTags,
      bool refreshMetadata,
    })
  >
  embedCalls = [];
  final List<String> cancelledIds = [];
  int cancelAllCount = 0;

  @override
  Future<void> embedInBackground({
    required String uid,
    required String garmentId,
    required GarmentSemanticSnapshot snapshot,
    required String? imageUrl,
    bool isSample = false,
    String? enLabel,
    List<String>? lifeTags,
    required bool refreshMetadata,
  }) async {
    embedCalls.add((
      uid: uid,
      garmentId: garmentId,
      snapshot: snapshot,
      imageUrl: imageUrl,
      isSample: isSample,
      enLabel: enLabel,
      lifeTags: lifeTags,
      refreshMetadata: refreshMetadata,
    ));
  }

  @override
  void cancelPending(String garmentId) {
    cancelledIds.add(garmentId);
  }

  @override
  void cancelAll() {
    cancelAllCount++;
  }
}

class FakeTryOnImageLoader implements TryOnImageLoader {
  @override
  Future<LoadedImageBytes> loadAsset(String assetPath) async {
    return LoadedImageBytes(
      bytes: kTestPngBytes,
      filename: assetPath.split('/').last,
      contentType: MediaType('image', 'png'),
    );
  }

  @override
  Future<LoadedImageBytes> loadGarment(GarmentItem item) async {
    return LoadedImageBytes(
      bytes: kTestPngBytes,
      filename: 'garment.png',
      contentType: MediaType('image', 'png'),
    );
  }
}

class FakeTryOnService implements TryOnService {
  TryOnRunResult? nextResult;
  Object? failWith;
  Completer<TryOnRunResult>? pendingCompleter;
  int calls = 0;
  int outfitCalls = 0;
  String? lastCategory;
  String? lastGarmentPhotoType;
  List<String>? lastOutfitCategories;

  @override
  Future<TryOnRunResult> tryOn({
    required LoadedImageBytes personImage,
    required LoadedImageBytes garmentImage,
    required String category,
    String garmentPhotoType = 'flat-lay',
  }) async {
    calls++;
    lastCategory = category;
    lastGarmentPhotoType = garmentPhotoType;
    if (pendingCompleter != null) {
      return pendingCompleter!.future;
    }
    if (failWith != null) throw failWith!;
    return nextResult ??
        TryOnRunResult(
          imageBytes: kTestPngBytes,
          contentType: 'image/png',
          fromCache: false,
        );
  }

  @override
  Future<TryOnRunResult> tryOnOutfit({
    required LoadedImageBytes personImage,
    required List<OutfitTryOnItem> items,
  }) async {
    calls++;
    outfitCalls++;
    lastOutfitCategories = items.map((e) => e.category).toList(growable: false);
    if (pendingCompleter != null) {
      return pendingCompleter!.future;
    }
    if (failWith != null) throw failWith!;
    return nextResult ??
        TryOnRunResult(
          imageBytes: kTestPngBytes,
          contentType: 'image/png',
          fromCache: false,
          stages: lastOutfitCategories!.join('>'),
        );
  }
}

class _InMemoryRoomBucket {
  _InMemoryRoomBucket(this.room);

  FittingRoom room;
  final List<RoomMember> members = [];
  final List<RoomGarmentSnapshot> rackItems = [];
  final List<RoomOutfitLook> looks = [];
  final List<RoomVote> votes = [];
  final List<RoomComment> comments = [];

  final roomCtrl = StreamController<FittingRoom?>.broadcast();
  final membersCtrl = StreamController<List<RoomMember>>.broadcast();
  final rackCtrl = StreamController<List<RoomGarmentSnapshot>>.broadcast();
  final looksCtrl = StreamController<List<RoomOutfitLook>>.broadcast();
  final votesCtrl = StreamController<List<RoomVote>>.broadcast();
  final commentsCtrl = StreamController<List<RoomComment>>.broadcast();

  void dispose() {
    roomCtrl.close();
    membersCtrl.close();
    rackCtrl.close();
    looksCtrl.close();
    votesCtrl.close();
    commentsCtrl.close();
  }
}

class InMemoryFittingRoomRepository implements FittingRoomRepository {
  final Map<String, _InMemoryRoomBucket> _rooms = {};
  final _hostedRoomsCtrl = StreamController<String>.broadcast();
  bool shouldFailMutation = false;
  String? fixedNextRoomCode;
  int _commentSeq = 1;

  FittingRoom? getRoomSnapshot(String code) => _rooms[code]?.room;

  void _notifyHostedLobby(String hostUid) {
    if (!_hostedRoomsCtrl.isClosed) {
      _hostedRoomsCtrl.add(hostUid);
    }
  }

  List<FittingRoom> _snapshotHostedOpenRooms(String uid) {
    final list = _rooms.values
        .where((b) => b.room.hostUid == uid && b.room.isOpen)
        .map((b) {
          final lookItems = b.looks.fold<int>(0, (acc, l) => acc + l.items.length);
          return b.room.copyWith(
            activeLookCount: b.looks.length,
            totalGarmentCount: lookItems + b.room.boardItems.length,
          );
        })
        .toList()
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return List<FittingRoom>.unmodifiable(list);
  }

  @override
  Stream<List<FittingRoom>> watchHostedOpenRooms(String uid) =>
      Stream.multi((controller) {
        controller.add(_snapshotHostedOpenRooms(uid));
        final sub = _hostedRoomsCtrl.stream.listen((changedUid) {
          if (changedUid == uid && !controller.isClosed) {
            controller.add(_snapshotHostedOpenRooms(uid));
          }
        }, onError: controller.addError);
        controller.onCancel = sub.cancel;
      });

  @override
  Future<List<FittingRoom>> loadHostedOpenRooms(String uid) async {
    return _snapshotHostedOpenRooms(uid);
  }

  @override
  Future<FittingRoom> createRoom({
    required AppUser host,
    required String title,
    required bool allowGuestContribute,
  }) async {
    if (shouldFailMutation) throw Exception('Create room failed');
    final code = fixedNextRoomCode ?? FittingRoomCode.generate();
    final now = DateTime.now();
    final hostName = (host.displayName?.trim().isNotEmpty ?? false)
        ? host.displayName!.trim()
        : host.greetingName;
    final room = FittingRoom(
      roomCode: code,
      hostUid: host.uid,
      hostName: hostName,
      title: title.trim().isEmpty ? 'Phối đồ cuối tuần' : title.trim(),
      allowGuestContribute: allowGuestContribute,
      status: 'open',
      createdAt: now,
      updatedAt: now,
    );
    final bucket = _InMemoryRoomBucket(room);
    bucket.members.add(
      RoomMember(
        uid: host.uid,
        displayName: hostName,
        photoUrl: host.photoUrl,
        role: 'host',
        joinedAt: now,
        lastActiveAt: now,
      ),
    );
    bucket.looks.add(
      RoomOutfitLook(
        id: 'look_1',
        title: 'Bộ #1',
        authorUid: host.uid,
        authorName: hostName,
        items: const [],
        tryOnPreview: null,
        createdAt: now,
        updatedAt: now,
      ),
    );
    _rooms[code] = bucket;
    _notifyHostedLobby(host.uid);
    return room;
  }

  @override
  Future<FittingRoom> createRoomWithOutfits({
    required AppUser host,
    required String title,
    required List<PreloadedRoomOutfit> outfits,
    bool allowGuestContribute = true,
  }) async {
    final validOutfits = outfits
        .where((o) => o.garments.isNotEmpty)
        .take(5)
        .toList(growable: false);
    final room = await createRoom(
      host: host,
      title: title,
      allowGuestContribute: allowGuestContribute,
    );
    if (validOutfits.isEmpty) return room;

    final bucket = _rooms[room.roomCode]!;
    final now = DateTime.now();
    final hostName = room.hostName;
    final seenIds = <String>{};
    for (final outfit in validOutfits) {
      for (final garment in outfit.garments.take(FittingRoom.maxBoardItems)) {
        if (!seenIds.add(garment.id)) continue;
        bucket.rackItems.add(
          RoomGarmentSnapshot.fromGarmentItem(
            garment,
            ownerUid: host.uid,
            ownerName: hostName,
            addedAt: now,
          ),
        );
      }
    }

    bucket.looks.clear();
    for (var i = 0; i < validOutfits.length; i++) {
      final outfit = validOutfits[i];
      final positioned = <RoomGarmentSnapshot>[];
      for (final garment in outfit.garments.take(FittingRoom.maxBoardItems)) {
        final snap = RoomGarmentSnapshot.fromGarmentItem(
          garment,
          ownerUid: host.uid,
          ownerName: hostName,
          addedAt: now,
        );
        positioned.add(snap.withDefaultFrameSlot(positioned));
      }
      final origin = RoomGarmentSnapshot.defaultFramePosition(i);
      bucket.looks.add(
        RoomOutfitLook(
          id: 'look_${i + 1}',
          title: outfit.title.trim().isEmpty ? 'Bộ #${i + 1}' : outfit.title.trim(),
          authorUid: host.uid,
          authorName: hostName,
          items: positioned,
          frameX: origin.x,
          frameY: origin.y,
          createdAt: now,
          updatedAt: now,
        ),
      );
    }
    return room;
  }

  @override
  Future<FittingRoom> joinRoom({
    required String roomCode,
    required AppUser user,
  }) async {
    final bucket = _rooms[roomCode];
    if (bucket == null) {
      throw const FittingRoomException(
        'Không tìm thấy phòng với mã này. Hãy kiểm tra lại mã 6 ký tự.',
      );
    }
    if (!bucket.room.isOpen) {
      throw const FittingRoomException(
        'Phòng thay đồ này đã được chủ phòng đóng.',
      );
    }
    final now = DateTime.now();
    final name = (user.displayName?.trim().isNotEmpty ?? false)
        ? user.displayName!.trim()
        : user.greetingName;
    final idx = bucket.members.indexWhere((m) => m.uid == user.uid);
    if (idx == -1) {
      bucket.members.add(
        RoomMember(
          uid: user.uid,
          displayName: name,
          photoUrl: user.photoUrl,
          role: bucket.room.hostUid == user.uid ? 'host' : 'guest',
          joinedAt: now,
          lastActiveAt: now,
        ),
      );
    } else {
      final old = bucket.members[idx];
      bucket.members[idx] = RoomMember(
        uid: old.uid,
        displayName: name,
        photoUrl: user.photoUrl,
        role: old.role,
        joinedAt: old.joinedAt,
        lastActiveAt: now,
      );
    }
    bucket.membersCtrl.add(List<RoomMember>.unmodifiable(bucket.members));
    return bucket.room;
  }

  @override
  Future<void> leaveRoom({required String roomCode, required String uid}) async {
    final bucket = _rooms[roomCode];
    if (bucket == null) return;
    if (bucket.room.hostUid != uid) {
      bucket.members.removeWhere((m) => m.uid == uid);
      bucket.membersCtrl.add(List<RoomMember>.unmodifiable(bucket.members));
    }
  }

  @override
  Stream<FittingRoom?> watchRoom(String roomCode) async* {
    yield _rooms[roomCode]?.room;
    final ctrl = _rooms[roomCode]?.roomCtrl;
    if (ctrl != null) yield* ctrl.stream;
  }

  @override
  Stream<List<RoomMember>> watchMembers(String roomCode) async* {
    yield List<RoomMember>.unmodifiable(_rooms[roomCode]?.members ?? const []);
    final ctrl = _rooms[roomCode]?.membersCtrl;
    if (ctrl != null) yield* ctrl.stream;
  }

  @override
  Stream<List<RoomGarmentSnapshot>> watchRackItems(String roomCode) async* {
    yield List<RoomGarmentSnapshot>.unmodifiable(
      _rooms[roomCode]?.rackItems ?? const [],
    );
    final ctrl = _rooms[roomCode]?.rackCtrl;
    if (ctrl != null) yield* ctrl.stream;
  }

  @override
  Stream<List<RoomOutfitLook>> watchLooks(String roomCode) async* {
    yield List<RoomOutfitLook>.unmodifiable(
      _rooms[roomCode]?.looks ?? const [],
    );
    final ctrl = _rooms[roomCode]?.looksCtrl;
    if (ctrl != null) yield* ctrl.stream;
  }

  @override
  Future<RoomOutfitLook> createLook({
    required String roomCode,
    required String lookId,
    required String title,
    required String authorUid,
    required String authorName,
    double? frameX,
    double? frameY,
  }) async {
    final now = DateTime.now();
    final look = RoomOutfitLook(
      id: lookId,
      title: title,
      authorUid: authorUid,
      authorName: authorName,
      items: const [],
      tryOnPreview: null,
      frameX: frameX,
      frameY: frameY,
      createdAt: now,
      updatedAt: now,
    );
    final bucket = _rooms[roomCode]!;
    bucket.looks.add(look);
    bucket.looksCtrl.add(List<RoomOutfitLook>.unmodifiable(bucket.looks));
    return look;
  }

  @override
  Future<void> updateLookPosition({
    required String roomCode,
    required String lookId,
    required double frameX,
    required double frameY,
  }) async {
    if (shouldFailMutation) throw Exception('Update failed');
    final bucket = _rooms[roomCode]!;
    final idx = bucket.looks.indexWhere((e) => e.id == lookId);
    if (idx != -1) {
      bucket.looks[idx] = bucket.looks[idx].copyWith(
        frameX: frameX,
        frameY: frameY,
        updatedAt: DateTime.now(),
      );
      bucket.looksCtrl.add(List<RoomOutfitLook>.unmodifiable(bucket.looks));
    }
  }

  @override
  Future<void> transferItemBetweenLookAndScratchpad({
    required String roomCode,
    String? sourceLookId,
    List<RoomGarmentSnapshot>? nextSourceLookItems,
    String? targetLookId,
    List<RoomGarmentSnapshot>? nextTargetLookItems,
    List<RoomGarmentSnapshot>? nextBoardItems,
    RoomGarmentSnapshot? rackItemToSave,
  }) async {
    if (shouldFailMutation) throw Exception('Update failed');
    final bucket = _rooms[roomCode]!;
    if (rackItemToSave != null &&
        !bucket.rackItems.any((e) => e.entryId == rackItemToSave.entryId)) {
      bucket.rackItems.insert(0, rackItemToSave);
      bucket.rackCtrl.add(List<RoomGarmentSnapshot>.unmodifiable(bucket.rackItems));
    }
    var looksChanged = false;
    if (sourceLookId != null && nextSourceLookItems != null) {
      final idx = bucket.looks.indexWhere((e) => e.id == sourceLookId);
      if (idx != -1) {
        bucket.looks[idx] = bucket.looks[idx].copyWith(
          items: nextSourceLookItems,
          updatedAt: DateTime.now(),
        );
        looksChanged = true;
      }
    }
    if (targetLookId != null && nextTargetLookItems != null) {
      final idx = bucket.looks.indexWhere((e) => e.id == targetLookId);
      if (idx != -1) {
        bucket.looks[idx] = bucket.looks[idx].copyWith(
          items: nextTargetLookItems,
          updatedAt: DateTime.now(),
        );
        looksChanged = true;
      }
    }
    if (looksChanged) {
      bucket.looksCtrl.add(List<RoomOutfitLook>.unmodifiable(bucket.looks));
    }
    if (nextBoardItems != null) {
      bucket.room = bucket.room.copyWith(
        boardItems: nextBoardItems,
        updatedAt: DateTime.now(),
      );
      bucket.roomCtrl.add(bucket.room);
    }
  }

  @override
  Future<void> putItemOnLook({
    required String roomCode,
    required String lookId,
    required RoomGarmentSnapshot item,
    required List<RoomGarmentSnapshot> nextItems,
    required bool saveToRack,
  }) async {
    if (shouldFailMutation) throw Exception('Update failed');
    final bucket = _rooms[roomCode]!;
    if (saveToRack && !bucket.rackItems.any((e) => e.entryId == item.entryId)) {
      bucket.rackItems.insert(0, item);
      bucket.rackCtrl.add(List<RoomGarmentSnapshot>.unmodifiable(bucket.rackItems));
    }
    final idx = bucket.looks.indexWhere((e) => e.id == lookId);
    if (idx != -1) {
      bucket.looks[idx] = bucket.looks[idx].copyWith(
        items: nextItems,
        updatedAt: DateTime.now(),
      );
      bucket.looksCtrl.add(List<RoomOutfitLook>.unmodifiable(bucket.looks));
    }
  }

  @override
  Future<void> updateLookItems({
    required String roomCode,
    required String lookId,
    required List<RoomGarmentSnapshot> items,
  }) async {
    if (shouldFailMutation) throw Exception('Update failed');
    final bucket = _rooms[roomCode]!;
    final idx = bucket.looks.indexWhere((e) => e.id == lookId);
    if (idx != -1) {
      bucket.looks[idx] = bucket.looks[idx].copyWith(
        items: items,
        updatedAt: DateTime.now(),
      );
      bucket.looksCtrl.add(List<RoomOutfitLook>.unmodifiable(bucket.looks));
    }
  }

  @override
  Future<void> deleteLook({
    required String roomCode,
    required String lookId,
  }) async {
    final bucket = _rooms[roomCode]!;
    bucket.looks.removeWhere((e) => e.id == lookId);
    bucket.looksCtrl.add(List<RoomOutfitLook>.unmodifiable(bucket.looks));
  }

  @override
  Future<void> publishLookTryOnResult({
    required String roomCode,
    required String lookId,
    required RoomTryOnResult? preview,
    required List<RoomTryOnResult> cache,
  }) async {
    final bucket = _rooms[roomCode]!;
    final idx = bucket.looks.indexWhere((e) => e.id == lookId);
    if (idx != -1) {
      bucket.looks[idx] = bucket.looks[idx].copyWith(
        tryOnPreview: preview,
        clearTryOnPreview: preview == null,
        updatedAt: DateTime.now(),
      );
      bucket.looksCtrl.add(List<RoomOutfitLook>.unmodifiable(bucket.looks));
    }
    bucket.room = bucket.room.copyWith(
      tryOnPreview: preview,
      clearTryOnPreview: preview == null,
      tryOnCache: cache,
      updatedAt: DateTime.now(),
    );
    bucket.roomCtrl.add(bucket.room);
  }

  @override
  Stream<List<RoomVote>> watchVotes(String roomCode) async* {
    yield List<RoomVote>.unmodifiable(_rooms[roomCode]?.votes ?? const []);
    final ctrl = _rooms[roomCode]?.votesCtrl;
    if (ctrl != null) yield* ctrl.stream;
  }

  @override
  Stream<List<RoomComment>> watchComments(String roomCode) async* {
    yield List<RoomComment>.unmodifiable(
      _rooms[roomCode]?.comments ?? const [],
    );
    final ctrl = _rooms[roomCode]?.commentsCtrl;
    if (ctrl != null) yield* ctrl.stream;
  }

  @override
  Future<void> putItemOnBoard({
    required String roomCode,
    required RoomGarmentSnapshot item,
    required List<RoomGarmentSnapshot> nextBoardItems,
    required bool saveToRack,
  }) async {
    if (shouldFailMutation) throw Exception('Update failed');
    final bucket = _rooms[roomCode]!;
    if (saveToRack && !bucket.rackItems.any((e) => e.entryId == item.entryId)) {
      bucket.rackItems.insert(0, item);
      bucket.rackCtrl.add(List<RoomGarmentSnapshot>.unmodifiable(bucket.rackItems));
    }
    bucket.room = bucket.room.copyWith(
      boardItems: nextBoardItems,
      updatedAt: DateTime.now(),
    );
    bucket.roomCtrl.add(bucket.room);
  }

  @override
  Future<void> updateBoardItems({
    required String roomCode,
    required List<RoomGarmentSnapshot> boardItems,
  }) async {
    if (shouldFailMutation) throw Exception('Update failed');
    final bucket = _rooms[roomCode]!;
    bucket.room = bucket.room.copyWith(
      boardItems: boardItems,
      updatedAt: DateTime.now(),
    );
    bucket.roomCtrl.add(bucket.room);
  }

  @override
  Future<void> removeRackItem({
    required String roomCode,
    required String entryId,
    List<RoomGarmentSnapshot>? nextBoardItems,
  }) async {
    final bucket = _rooms[roomCode]!;
    bucket.rackItems.removeWhere((e) => e.entryId == entryId);
    bucket.rackCtrl.add(List<RoomGarmentSnapshot>.unmodifiable(bucket.rackItems));
    if (nextBoardItems != null) {
      bucket.room = bucket.room.copyWith(
        boardItems: nextBoardItems,
        updatedAt: DateTime.now(),
      );
      bucket.roomCtrl.add(bucket.room);
    }
  }

  @override
  Future<void> setVote({
    required String roomCode,
    required String lookId,
    required String uid,
    required RoomVote? vote,
  }) async {
    final bucket = _rooms[roomCode]!;
    bucket.votes.removeWhere((v) => v.lookId == lookId && v.uid == uid);
    if (vote != null) {
      bucket.votes.add(vote);
    }
    bucket.votesCtrl.add(List<RoomVote>.unmodifiable(bucket.votes));
  }

  @override
  Future<void> addComment({
    required String roomCode,
    required String authorUid,
    required String authorName,
    required String text,
    String? lookId,
  }) async {
    final bucket = _rooms[roomCode]!;
    bucket.comments.insert(
      0,
      RoomComment(
        id: 'c-${_commentSeq++}',
        authorUid: authorUid,
        authorName: authorName,
        text: text,
        lookId: lookId != null && lookId.trim().isNotEmpty ? lookId.trim() : null,
        createdAt: DateTime.now(),
      ),
    );
    bucket.commentsCtrl.add(List<RoomComment>.unmodifiable(bucket.comments));
  }

  @override
  Future<void> updateRoomSettings({
    required String roomCode,
    bool? allowGuestContribute,
    String? status,
  }) async {
    final bucket = _rooms[roomCode]!;
    bucket.room = bucket.room.copyWith(
      allowGuestContribute: allowGuestContribute,
      status: status,
      updatedAt: DateTime.now(),
    );
    bucket.roomCtrl.add(bucket.room);
    _notifyHostedLobby(bucket.room.hostUid);
  }

  @override
  Future<void> publishTryOnResult({
    required String roomCode,
    required RoomTryOnResult? preview,
    required List<RoomTryOnResult> cache,
  }) async {
    final bucket = _rooms[roomCode]!;
    bucket.room = bucket.room.copyWith(
      tryOnPreview: preview,
      clearTryOnPreview: preview == null,
      tryOnCache: cache,
      updatedAt: DateTime.now(),
    );
    bucket.roomCtrl.add(bucket.room);
  }

  void emitStreamError(String roomCode, Object error) {
    final bucket = _rooms[roomCode];
    if (bucket == null) return;
    bucket.roomCtrl.addError(error);
    bucket.membersCtrl.addError(error);
    bucket.rackCtrl.addError(error);
    bucket.looksCtrl.addError(error);
    bucket.votesCtrl.addError(error);
    bucket.commentsCtrl.addError(error);
  }

  void dispose() {
    _hostedRoomsCtrl.close();
    for (final bucket in _rooms.values) {
      bucket.dispose();
    }
  }
}
