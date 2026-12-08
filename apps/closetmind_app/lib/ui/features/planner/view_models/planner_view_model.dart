import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../../data/repositories/planner_repository.dart';
import '../../../../data/services/closet_api_client.dart';
import '../../../../data/services/outfit_planner_service.dart';
import '../../../../domain/models/fitting_room_models.dart';
import '../../../../domain/models/garment_item.dart';
import '../../../../domain/models/planner_models.dart';
import '../../../../domain/models/travel_packing_models.dart';

enum PlannerMode { weekly, travel }

class PlannerViewModel extends ChangeNotifier {
  PlannerViewModel({
    required this._repository,
    required this._service,
  });

  static const Set<String> _mainCategories = {'top', 'pants', 'skirt', 'dress', 'shoes'};
  static const int maxQuickExcluded = 30;
  static const int maxOutfitItems = 6;
  static const List<String> addCategoryOrder = [
    'outerwear',
    'shoes',
    'accessory',
    'top',
    'pants',
    'skirt',
    'dress',
  ];
  static const String missingItemsMessage =
      'Tủ chưa đủ nhóm: cần Áo + Quần/Chân váy hoặc Váy liền + Giày.';

  final PlannerRepository _repository;
  final OutfitPlannerService _service;

  String? _uid;
  List<GarmentItem> _items = const [];
  StyleMemory _memory = const StyleMemory();
  WeeklyPlan? _savedPlan;
  WeeklyPlan? _draftPlan;
  int _selectedDay = 0;
  bool _isLoading = false;
  bool _isGenerating = false;
  bool _isSavingDraft = false;
  int? _swappingIndex;
  bool _isMutating = false;
  bool _pendingQuickOpen = false;
  String? _errorMessage;
  String? _noticeMessage;

  // Inline Tap-to-Swap state.
  String? _editingGarmentId;
  String? _addingCategory;
  WeeklyDayPlan? _preEditDaySnapshot;
  int? _editingDayIndex;
  bool _hasPendingInlineSave = false;

  // Cấu hình lịch tuần.
  int _dayCount = 7;
  String _occasion = 'casual';
  String _note = '';
  final List<PlannerDayOverride> _dayOverrides = List.generate(
    7,
    (_) => const PlannerDayOverride(occasion: 'casual'),
  );

  // Chế độ & Vali du lịch AI.
  PlannerMode _mode = PlannerMode.weekly;
  TravelPackingPlan? _travelPlan;
  int _selectedTravelDay = 0;
  bool _isGeneratingTravel = false;
  int? _swappingTravelIndex;
  StreamSubscription<TravelPackingPlan?>? _packingSub;

  String _travelDestination = 'Đà Lạt';
  int _travelDayCount = 4;
  String _travelDefaultOccasion = 'casual';
  final List<PlannerDayOverride> _travelDayOverrides = List.generate(
    7,
    (_) => const PlannerDayOverride(occasion: 'casual'),
  );
  List<String> _travelConcepts = ['Cà phê gỗ Vintage'];
  String _travelUserNeeds = '';

  // Phối nhanh hôm nay.
  String _quickOccasion = 'casual';
  String _quickPreferences = '';
  PreferenceAnalysis? _analysis;
  List<OutfitLook> _quickOutfits = const [];
  final List<List<String>> _quickExcluded = [];
  final Set<String> _quickWorn = {};
  bool _isQuickBusy = false;
  String? _quickError;
  String? _quickNotice;

  String? get currentUid => _uid;
  List<GarmentItem> get items => _items;
  Map<String, GarmentItem> get itemsById => {for (final item in _items) item.id: item};
  Set<String> get validItemIds => _items.map((e) => e.id).toSet();
  StyleMemory get memory => _memory;
  WeeklyPlan? get plan => _draftPlan ?? _savedPlan;
  WeeklyPlan? get savedPlan => _savedPlan;
  bool get hasUnsavedDraft => _draftPlan != null;
  int get selectedDay => _selectedDay;
  bool get isLoading => _isLoading;
  bool get isGenerating => _isGenerating;
  bool get isSavingDraft => _isSavingDraft;
  int? get swappingIndex => _swappingIndex;
  bool get isMutating => _isMutating;
  bool get isBusy =>
      _isGenerating ||
      _isSavingDraft ||
      _swappingIndex != null ||
      _isMutating ||
      _isGeneratingTravel ||
      _swappingTravelIndex != null;
  bool get pendingQuickOpen => _pendingQuickOpen;
  String? get errorMessage => _errorMessage;
  String? get noticeMessage => _noticeMessage;
  bool get isInlineEditing => _editingGarmentId != null || _addingCategory != null;
  String? get editingGarmentId => _editingGarmentId;
  String? get addingCategory => _addingCategory;
  bool get isAddingGarment => _addingCategory != null;

  int get dayCount => _dayCount;
  String get occasion => _occasion;
  String get note => _note;
  List<PlannerDayOverride> get dayOverrides => List.unmodifiable(_dayOverrides);

  PlannerMode get mode => _mode;
  TravelPackingPlan? get travelPlan => _travelPlan;
  int get selectedTravelDay => _selectedTravelDay;
  bool get isGeneratingTravel => _isGeneratingTravel;
  int? get swappingTravelIndex => _swappingTravelIndex;
  String get travelDestination => _travelDestination;
  int get travelDayCount => _travelDayCount;
  String get travelDefaultOccasion => _travelDefaultOccasion;
  List<PlannerDayOverride> get travelDayOverrides =>
      List.unmodifiable(_travelDayOverrides);
  List<String> get travelConcepts => List.unmodifiable(_travelConcepts);
  String get travelUserNeeds => _travelUserNeeds;

  String get quickOccasion => _quickOccasion;
  String get quickPreferences => _quickPreferences;
  PreferenceAnalysis? get analysis => _analysis;
  List<OutfitLook> get quickOutfits => _quickOutfits;
  bool get isQuickBusy => _isQuickBusy;
  String? get quickError => _quickError;
  String? get quickNotice => _quickNotice;

  CityOption? get city => PlannerCatalog.cityById(_memory.cityId);

  /// Cần Áo + (Quần|Chân váy) hoặc Váy liền + Giày — khớp luật Backend.
  bool get canMakeOutfit {
    final cats = _items.map((e) => e.category).toSet();
    final hasBottom = cats.contains('pants') || cats.contains('skirt');
    return (cats.contains('top') && hasBottom) ||
        (cats.contains('dress') && cats.contains('shoes'));
  }

  bool isDayWorn(int index) {
    final current = plan;
    return current != null && index < current.days.length && current.days[index].wornAt != null;
  }

  bool isQuickWorn(OutfitLook look) => _quickWorn.contains(outfitKey(look.itemIds));

  bool isLiked(Iterable<String> ids) => _memory.isLiked(ids);

  // ───────────── Vòng đời ─────────────

  Future<void> detachRealtime() async {
    final sub = _packingSub;
    _packingSub = null;
    await sub?.cancel();
  }

  void bindUser(String? uid) {
    if (_uid == uid) return;
    _uid = uid;
    unawaited(_packingSub?.cancel());
    _packingSub = null;
    _memory = const StyleMemory();
    _savedPlan = null;
    _draftPlan = null;
    _travelPlan = null;
    _selectedTravelDay = 0;
    _isGeneratingTravel = false;
    _swappingTravelIndex = null;
    _isSavingDraft = false;
    _pendingQuickOpen = false;
    _selectedDay = 0;
    _errorMessage = null;
    _noticeMessage = null;
    _clearInlineEditState();
    _analysis = null;
    _quickOutfits = const [];
    _quickExcluded.clear();
    _quickWorn.clear();
    _quickError = null;
    _quickNotice = null;
    _isLoading = uid != null;
    notifyListeners();
    if (uid != null) {
      _load(uid);
      try {
        _packingSub = _repository.watchPackingPlan(uid).listen(
          (incoming) {
            if (_uid != uid) return;
            if (isInlineEditing && _mode == PlannerMode.travel) return;
            _travelPlan = incoming;
            if (incoming == null || incoming.days.isEmpty) {
              _selectedTravelDay = 0;
            } else if (_selectedTravelDay >= incoming.days.length) {
              _selectedTravelDay = incoming.days.length - 1;
            }
            notifyListeners();
          },
          onError: (_) {},
        );
      } catch (_) {}
    }
  }

  @override
  void dispose() {
    unawaited(_packingSub?.cancel());
    _packingSub = null;
    super.dispose();
  }

  void updateItems(List<GarmentItem> items) {
    if (identical(items, _items)) return;
    _items = items;
    notifyListeners();
  }

  Future<void> _load(String uid) async {
    try {
      final memory = await _repository.loadStyleMemory(uid);
      final plan = await _repository.loadPlan(uid);
      if (_uid != uid) return;
      _memory = memory;
      _savedPlan = plan;
      _draftPlan = null;
      _selectedDay = _todayIndex(plan);
    } catch (_) {
      if (_uid != uid) return;
      _errorMessage = 'Không thể tải lịch tuần đã lưu. Vui lòng kiểm tra kết nối mạng.';
    } finally {
      if (_uid == uid) {
        _isLoading = false;
        notifyListeners();
      }
    }
  }

  int _todayIndex(WeeklyPlan? plan) {
    if (plan == null) return 0;
    final today = dateKey(DateTime.now());
    final index = plan.days.indexWhere((d) => d.date.compareTo(today) >= 0);
    return index == -1 ? 0 : index;
  }

  // ───────────── Cấu hình ─────────────

  void setDayCount(int value) {
    final next = value.clamp(3, 7);
    if (next == _dayCount) return;
    _dayCount = next;
    notifyListeners();
  }

  void setOccasion(String value) {
    if (value == _occasion) return;
    final previous = _occasion;
    _occasion = value;
    for (var i = 0; i < _dayOverrides.length; i++) {
      if (_dayOverrides[i].occasion == previous) {
        _dayOverrides[i] = _dayOverrides[i].copyWith(occasion: value);
      }
    }
    notifyListeners();
  }

  void setDayOverride(int index, {String? occasion, String? note}) {
    if (index < 0 || index >= _dayOverrides.length) return;
    final current = _dayOverrides[index];
    final nextNote = note == null
        ? current.note
        : (note.length > 120 ? note.substring(0, 120) : note);
    _dayOverrides[index] = current.copyWith(
      occasion: occasion ?? current.occasion,
      note: nextNote,
    );
    notifyListeners();
  }

  void setNote(String value) {
    _note = value.length > 120 ? value.substring(0, 120) : value;
  }

  void setMode(PlannerMode nextMode) {
    if (_mode == nextMode) return;
    if (isInlineEditing) {
      unawaited(finishInlineEdit());
    }
    _mode = nextMode;
    _errorMessage = null;
    notifyListeners();
  }

  void setTravelDestination(String value) {
    _travelDestination = value.length > 120 ? value.substring(0, 120) : value;
    notifyListeners();
  }

  void setTravelDayCount(int value) {
    final next = value.clamp(3, 7);
    if (next == _travelDayCount) return;
    _travelDayCount = next;
    notifyListeners();
  }

  void setTravelDefaultOccasion(String value) {
    if (value == _travelDefaultOccasion) return;
    final previous = _travelDefaultOccasion;
    _travelDefaultOccasion = value;
    for (var i = 0; i < _travelDayOverrides.length; i++) {
      if (_travelDayOverrides[i].occasion == previous) {
        _travelDayOverrides[i] = _travelDayOverrides[i].copyWith(
          occasion: value,
        );
      }
    }
    notifyListeners();
  }

  void setTravelDayOverride(int index, {String? occasion, String? note}) {
    if (index < 0 || index >= _travelDayOverrides.length) return;
    final current = _travelDayOverrides[index];
    final nextNote = note == null
        ? current.note
        : (note.length > 120 ? note.substring(0, 120) : note);
    _travelDayOverrides[index] = current.copyWith(
      occasion: occasion ?? current.occasion,
      note: nextNote,
    );
    notifyListeners();
  }

  void toggleTravelConcept(String concept) {
    final clean = concept.trim();
    if (clean.isEmpty) return;
    final next = [..._travelConcepts];
    if (!next.remove(clean)) {
      if (next.length >= kMaxPackingConcepts) {
        _noticeMessage =
            'Chọn tối đa $kMaxPackingConcepts phong cách chuyến đi.';
        notifyListeners();
        return;
      }
      next.add(clean);
    }
    _travelConcepts = next;
    notifyListeners();
  }

  void setTravelUserNeeds(String value) {
    _travelUserNeeds = value.length > 240 ? value.substring(0, 240) : value;
  }

  void selectTravelDay(int index) {
    final current = _travelPlan;
    if (current == null || index < 0 || index >= current.days.length) return;
    if (_selectedTravelDay == index) return;
    if (isInlineEditing) {
      unawaited(finishInlineEdit());
    }
    _selectedTravelDay = index;
    notifyListeners();
  }

  void selectDay(int index) {
    final current = plan;
    if (current == null || index < 0 || index >= current.days.length) return;
    if (_selectedDay == index) return;
    if (isInlineEditing) {
      finishInlineEdit();
    }
    _selectedDay = index;
    notifyListeners();
  }

  void clearMessages() {
    if (_errorMessage == null && _noticeMessage == null) return;
    _errorMessage = null;
    _noticeMessage = null;
    notifyListeners();
  }

  // ───────────── Style Memory ─────────────

  Future<void> setStylePreset(String key) {
    if (!PlannerCatalog.stylePresets.containsKey(key) || key == _memory.stylePreset) {
      return Future.value();
    }
    return _commitMemory(_memory.copyWith(stylePreset: key));
  }

  Future<void> setCity(String cityId) {
    if (cityId == _memory.cityId) return Future.value();
    return _commitMemory(_memory.copyWith(cityId: cityId));
  }

  Future<void> toggleColor(String color) {
    final colors = [..._memory.preferredColors];
    if (!colors.remove(color)) {
      if (colors.length >= StyleMemory.maxColors) {
        _errorMessage = 'Chỉ chọn tối đa ${StyleMemory.maxColors} màu yêu thích.';
        notifyListeners();
        return Future.value();
      }
      colors.add(color);
    }
    return _commitMemory(_memory.copyWith(preferredColors: colors));
  }

  Future<void> addStyleTag(String raw) {
    final tag = raw.trim();
    if (tag.isEmpty || tag.length > StyleMemory.maxTagLength) return Future.value();
    if (_memory.preferredStyleTags.contains(tag) ||
        _memory.preferredStyleTags.length >= StyleMemory.maxTags) {
      return Future.value();
    }
    return _commitMemory(_memory.copyWith(preferredStyleTags: [..._memory.preferredStyleTags, tag]));
  }

  Future<void> removeStyleTag(String tag) => _commitMemory(
    _memory.copyWith(preferredStyleTags: _memory.preferredStyleTags.where((e) => e != tag).toList()),
  );

  Future<void> setAvoided(String itemId, bool avoided) {
    final ids = _memory.avoidedItemIds.where((e) => e != itemId).toList();
    if (avoided) {
      if (ids.length >= StyleMemory.maxAvoided) {
        _errorMessage = 'Chỉ hạn chế tối đa ${StyleMemory.maxAvoided} món.';
        notifyListeners();
        return Future.value();
      }
      ids.add(itemId);
    }
    return _commitMemory(_memory.copyWith(avoidedItemIds: ids));
  }

  Future<void> toggleLike(List<String> itemIds) {
    final ids = itemIds.where(validItemIds.contains).toList();
    if (ids.length < 2) return Future.value();
    final rest = _memory.likedOutfits.where((e) => !sameIdSet(e, ids)).toList();
    final liked = _memory.isLiked(ids) ? rest : [ids, ...rest];
    return _commitMemory(_memory.copyWith(likedOutfits: liked));
  }

  Future<void> removeLiked(List<String> itemIds) => _commitMemory(
    _memory.copyWith(likedOutfits: _memory.likedOutfits.where((e) => !sameIdSet(e, itemIds)).toList()),
  );

  Future<void> _commitMemory(StyleMemory next) async {
    final uid = _uid;
    _memory = _items.isEmpty ? next : next.sanitized(validItemIds);
    notifyListeners();
    if (uid == null) return;
    try {
      await _repository.saveStyleMemory(uid, _memory);
    } catch (_) {
      _errorMessage = 'Chưa lưu được Gu thời trang. Vui lòng thử lại.';
      notifyListeners();
    }
  }

  // ───────────── Lịch tuần ─────────────

  PlannerContext _context() => PlannerContext(
    items: _items,
    stylePreset: _memory.stylePreset,
    styleMemory: _memory,
    location: city,
  );

  String _message(Object error) => error is ClosetApiException
      ? error.message
      : 'Có lỗi xảy ra. Vui lòng thử lại.';

  Future<void> generateWeek({DateTime? now}) async {
    final uid = _uid;
    if (uid == null || isBusy) return;
    if (!canMakeOutfit) {
      _errorMessage = missingItemsMessage;
      notifyListeners();
      return;
    }

    final today = now ?? DateTime.now();
    final fallbackNote = _note.trim();
    _clearInlineEditState();
    _isGenerating = true;
    _errorMessage = null;
    _noticeMessage = null;
    notifyListeners();
    try {
      final result = await _service.generateWeek(
        context: _context(),
        days: [
          for (var i = 0; i < _dayCount; i++)
            WeeklyDayRequest(
              date: DateTime(today.year, today.month, today.day + i),
              occasion: _dayOverrides[i].occasion,
              note: _dayOverrides[i].note.trim().isNotEmpty
                  ? _dayOverrides[i].note.trim()
                  : (fallbackNote.isEmpty ? null : fallbackNote),
            ),
        ],
      );
      if (_uid != uid) return;
      if (result.days.isEmpty) {
        _errorMessage = 'AI chưa phối được lịch lần này. Hãy thử lại.';
        return;
      }
      _draftPlan = WeeklyPlan(days: result.days, notice: result.notice, createdAt: today);
      _selectedDay = 0;
      _noticeMessage = result.notice;
    } catch (e) {
      if (_uid == uid) _errorMessage = _message(e);
    } finally {
      if (_uid == uid) {
        _isGenerating = false;
        notifyListeners();
      }
    }
  }

  Future<bool> confirmDraftPlan() async {
    final uid = _uid;
    final draft = _draftPlan;
    if (uid == null || draft == null || isBusy) return false;

    _isSavingDraft = true;
    _errorMessage = null;
    _noticeMessage = null;
    notifyListeners();
    try {
      await _repository.savePlan(uid, draft);
      if (_uid != uid) return false;
      _savedPlan = draft;
      _draftPlan = null;
      _noticeMessage = 'Đã lưu lịch phối tuần.';
      return true;
    } catch (_) {
      if (_uid == uid) {
        _errorMessage = 'Chưa lưu được lịch lên đám mây. Bạn có thể bấm Lưu lại.';
      }
      return false;
    } finally {
      if (_uid == uid) {
        _isSavingDraft = false;
        notifyListeners();
      }
    }
  }

  void discardDraftPlan() {
    if (_draftPlan == null || isBusy) return;
    _clearInlineEditState();
    _draftPlan = null;
    _selectedDay = _todayIndex(_savedPlan);
    _errorMessage = null;
    _noticeMessage = _savedPlan != null
        ? 'Đã hủy bản nháp và giữ lại lịch trước đó.'
        : 'Đã hủy bản nháp.';
    notifyListeners();
  }

  Future<void> swapDay(int index) async {
    final uid = _uid;
    final current = plan;
    if (uid == null || current == null || index < 0 || index >= current.days.length || isBusy) return;
    final valid = validItemIds;
    final day = current.days[index].pruned(valid);
    if (day == null) {
      _errorMessage = 'Bộ này có món đã bị xóa khỏi tủ. Hãy tạo lại lịch tuần.';
      notifyListeners();
      return;
    }

    _clearInlineEditState();
    _swappingIndex = index;
    _errorMessage = null;
    _noticeMessage = null;
    notifyListeners();
    try {
      final result = await _service.swapDay(
        context: _context(),
        target: day,
        excluded: _validSets(day.skippedOutfits, valid),
        previousDayItemIds: index > 0 ? current.days[index - 1].pruned(valid)?.itemIds : null,
        nextDayItemIds: index < current.days.length - 1 ? current.days[index + 1].pruned(valid)?.itemIds : null,
      );
      if (_uid != uid) return;
      final next = result.day;
      if (next == null) {
        _noticeMessage = result.notice ?? 'Không còn bộ mới phù hợp cho ngày này.';
        return;
      }
      final skipped = _capLast([...day.skippedOutfits, day.itemIds], WeeklyDayPlan.maxSkipped);
      final days = [...current.days];
      days[index] = day.copyWith(
        look: next.look,
        weather: next.weather,
        hasAdjacentRepeat: next.hasAdjacentRepeat,
        isManuallyEdited: false,
        skippedOutfits: skipped,
        clearWornAt: true,
      );
      final updated = current.copyWith(days: days);
      _noticeMessage = result.notice;
      if (_draftPlan != null) {
        _draftPlan = updated;
      } else {
        _savedPlan = updated;
        await _persistPlan(uid, updated);
      }
    } catch (e) {
      if (_uid == uid) _errorMessage = _message(e);
    } finally {
      if (_uid == uid) {
        _swappingIndex = null;
        notifyListeners();
      }
    }
  }

  Future<void> applyQuickToSelectedDay(OutfitLook look) async {
    final uid = _uid;
    final current = plan;
    if (uid == null || current == null || _selectedDay >= current.days.length) return;
    _clearInlineEditState();
    final days = [...current.days];
    days[_selectedDay] = days[_selectedDay].copyWith(
      look: look,
      hasAdjacentRepeat: false,
      isManuallyEdited: false,
      clearWornAt: true,
    );
    final updated = current.copyWith(days: days);
    if (_draftPlan != null) {
      _draftPlan = updated;
      notifyListeners();
      return;
    }
    _savedPlan = updated;
    notifyListeners();
    await _persistPlan(uid, updated);
  }

  Future<void> _persistPlan(String uid, WeeklyPlan target) async {
    try {
      await _repository.savePlan(uid, target);
    } catch (_) {
      if (_uid == uid) {
        _errorMessage = 'Đã phối xong nhưng chưa lưu được lịch lên đám mây.';
      }
    }
  }

  // ───────────── Vali du lịch AI ─────────────

  Future<void> generateTravelPack({DateTime? now}) async {
    final uid = _uid;
    if (uid == null || isBusy) return;
    if (!canMakeOutfit) {
      _errorMessage = missingItemsMessage;
      notifyListeners();
      return;
    }
    final dest = _travelDestination.trim();
    if (dest.length < 2) {
      _errorMessage = 'Vui lòng nhập tên điểm đến (ít nhất 2 ký tự).';
      notifyListeners();
      return;
    }

    final today = now ?? DateTime.now();
    _clearInlineEditState();
    _isGeneratingTravel = true;
    _errorMessage = null;
    _noticeMessage = null;
    notifyListeners();

    try {
      final generated = await _service.generateTravelPack(
        context: _context(),
        destination: dest,
        days: [
          for (var i = 0; i < _travelDayCount; i++)
            WeeklyDayRequest(
              date: DateTime(today.year, today.month, today.day + i),
              occasion: _travelDayOverrides[i].occasion,
              note: _travelDayOverrides[i].note.trim().isEmpty
                  ? null
                  : _travelDayOverrides[i].note.trim(),
            ),
        ],
        concepts: _travelConcepts,
        userNeeds: _travelUserNeeds.trim().isEmpty
            ? null
            : _travelUserNeeds.trim(),
      );
      if (_uid != uid) return;
      if (generated.days.isEmpty) {
        _errorMessage = 'AI chưa xếp được vali cho chuyến đi này. Hãy thử lại.';
        return;
      }
      final stats = recomputePackingStats(
        days: generated.days,
        checkedItemIds: generated.checkedItemIds,
        itemsById: itemsById,
      );
      final normalized = generated.copyWith(
        packedItemIds: generated.packedItemIds.isNotEmpty
            ? generated.packedItemIds
            : stats.packedItemIds,
        checkedItemIds: stats.checkedItemIds,
        totalOutfitSlots: generated.totalOutfitSlots > 0
            ? generated.totalOutfitSlots
            : stats.totalOutfitSlots,
        savedItemCount: generated.savedItemCount > 0
            ? generated.savedItemCount
            : stats.savedItemCount,
      );
      _travelPlan = normalized;
      _selectedTravelDay = 0;
      _noticeMessage = normalized.notice;
      await _repository.savePackingPlan(uid, normalized);
    } catch (e) {
      if (_uid == uid) _errorMessage = _message(e);
    } finally {
      if (_uid == uid) {
        _isGeneratingTravel = false;
        notifyListeners();
      }
    }
  }

  Future<void> swapTravelDay(int index) async {
    final uid = _uid;
    final current = _travelPlan;
    if (uid == null ||
        current == null ||
        index < 0 ||
        index >= current.days.length ||
        isBusy) {
      return;
    }
    final valid = validItemIds;
    final day = current.days[index].pruned(valid);
    if (day == null) {
      _errorMessage = 'Bộ này có món đã bị xóa khỏi tủ. Hãy xếp lại vali.';
      notifyListeners();
      return;
    }

    _clearInlineEditState();
    _swappingTravelIndex = index;
    _errorMessage = null;
    _noticeMessage = null;
    notifyListeners();

    try {
      final result = await _service.swapTravelDay(
        context: _context(),
        plan: current,
        dayIndex: index,
      );
      if (_uid != uid) return;
      final next = result.day;
      if (next == null) {
        _noticeMessage =
            result.notice ?? 'Không còn bộ mới phù hợp cho ngày này.';
        return;
      }
      final skipped = _capLast(
        [...day.skippedOutfits, day.itemIds],
        WeeklyDayPlan.maxSkipped,
      );
      final days = [...current.days];
      days[index] = day.copyWith(
        look: next.look,
        weather: next.weather,
        hasAdjacentRepeat: next.hasAdjacentRepeat,
        isManuallyEdited: false,
        skippedOutfits: skipped,
        clearWornAt: true,
      );
      final stats = recomputePackingStats(
        days: days,
        checkedItemIds: current.checkedItemIds,
        itemsById: itemsById,
      );
      final updated = current.copyWith(
        days: days,
        packedItemIds: stats.packedItemIds,
        checkedItemIds: stats.checkedItemIds,
        totalOutfitSlots: stats.totalOutfitSlots,
        savedItemCount: stats.savedItemCount,
        agentSteps: result.agentSteps.isNotEmpty
            ? result.agentSteps
            : current.agentSteps,
      );
      _travelPlan = updated;
      _noticeMessage = result.notice;
      await _repository.savePackingPlan(uid, updated);
    } catch (e) {
      if (_uid == uid) _errorMessage = _message(e);
    } finally {
      if (_uid == uid) {
        _swappingTravelIndex = null;
        notifyListeners();
      }
    }
  }

  Future<void> toggleTravelCheckedItem(String itemId) async {
    final uid = _uid;
    final current = _travelPlan;
    if (uid == null || current == null) return;
    if (!current.packedItemIds.contains(itemId)) return;

    final prevChecked = current.checkedItemIds;
    final nextChecked = prevChecked.contains(itemId)
        ? prevChecked.where((id) => id != itemId).toList(growable: false)
        : [...prevChecked, itemId];

    _travelPlan = current.copyWith(checkedItemIds: nextChecked);
    _errorMessage = null;
    notifyListeners();

    try {
      await _repository.updatePackingCheckedItems(uid, nextChecked);
    } catch (_) {
      if (_uid == uid && _travelPlan != null) {
        _travelPlan = _travelPlan!.copyWith(checkedItemIds: prevChecked);
        _errorMessage = 'Chưa cập nhật được bảng xếp đồ. Vui lòng thử lại.';
        notifyListeners();
      }
    }
  }

  Future<void> deleteTravelPlan() async {
    final uid = _uid;
    if (uid == null || _travelPlan == null || isBusy) return;
    _clearInlineEditState();
    _isMutating = true;
    _errorMessage = null;
    _noticeMessage = null;
    notifyListeners();
    try {
      await _repository.deletePackingPlan(uid);
      if (_uid != uid) return;
      _travelPlan = null;
      _selectedTravelDay = 0;
      _noticeMessage = 'Đã xóa vali du lịch hiện tại.';
    } catch (_) {
      if (_uid == uid) {
        _errorMessage = 'Không thể xóa vali du lịch lúc này. Vui lòng thử lại.';
      }
    } finally {
      if (_uid == uid) {
        _isMutating = false;
        notifyListeners();
      }
    }
  }

  List<PreloadedRoomOutfit> buildRoomOutfitsForCurrentMode() {
    final days = _mode == PlannerMode.travel ? _travelPlan?.days : plan?.days;
    if (days == null || days.isEmpty) return const [];
    final startIdx =
        (_mode == PlannerMode.travel ? _selectedTravelDay : _selectedDay)
            .clamp(0, days.length - 1);
    final rotated = [
      ...days.sublist(startIdx),
      ...days.sublist(0, startIdx),
    ];
    final byId = itemsById;
    final outfits = <PreloadedRoomOutfit>[];
    for (var i = 0; i < rotated.length && outfits.length < 5; i++) {
      final day = rotated[i];
      final garments = [
        for (final id in day.itemIds)
          if (byId[id] != null) byId[id]!,
      ];
      if (garments.isEmpty) continue;
      final dt = day.dateTime;
      final shortDate = dt != null
          ? '${dt.day.toString().padLeft(2, '0')}/${dt.month.toString().padLeft(2, '0')}'
          : day.date;
      outfits.add(
        PreloadedRoomOutfit(
          title: 'Ngày ${i + 1} ($shortDate)',
          garments: garments,
        ),
      );
    }
    return outfits;
  }

  // ───────────── Inline Tap-to-Swap ─────────────

  List<WeeklyDayPlan>? get _activeDays =>
      _mode == PlannerMode.travel ? _travelPlan?.days : plan?.days;

  int get _activeDayIndex =>
      _mode == PlannerMode.travel ? _selectedTravelDay : _selectedDay;

  bool isValidOutfitIds(List<String> ids) {
    if (ids.length < 2 || ids.length > maxOutfitItems) return false;
    final byId = itemsById;
    final cats = <String>{};
    for (final id in ids) {
      final item = byId[id];
      if (item == null) return false;
      cats.add(item.category);
    }
    final hasBottom = cats.contains('pants') || cats.contains('skirt');
    return (cats.contains('top') && hasBottom) ||
        (cats.contains('dress') && cats.contains('shoes'));
  }

  bool canRemoveGarmentFromSelectedDay(String garmentId) {
    final days = _activeDays;
    final idx = _activeDayIndex;
    if (days == null || idx < 0 || idx >= days.length) return false;
    final ids = days[idx].itemIds;
    if (!ids.contains(garmentId)) return false;
    final remaining = ids.where((id) => id != garmentId).toList();
    return isValidOutfitIds(remaining);
  }

  List<GarmentItem> swapCandidatesFor(String garmentId) {
    final byId = itemsById;
    final target = byId[garmentId];
    if (target == null) return const [];
    final days = _activeDays;
    final idx = _activeDayIndex;
    final dayIds = (days != null && idx >= 0 && idx < days.length)
        ? days[idx].itemIds.toSet()
        : <String>{};
    final others = _items
        .where((e) => e.category == target.category && e.id != garmentId && !dayIds.contains(e.id))
        .toList();
    return [target, ...others];
  }

  List<GarmentItem> addCandidatesFor(String category) {
    final days = _activeDays;
    final idx = _activeDayIndex;
    final dayIds = (days != null && idx >= 0 && idx < days.length)
        ? days[idx].itemIds.toSet()
        : <String>{};
    return _items
        .where((e) => e.category == category && !dayIds.contains(e.id))
        .toList();
  }

  void startEditingGarment(String garmentId) {
    final days = _activeDays;
    final idx = _activeDayIndex;
    if (days == null || idx < 0 || idx >= days.length || isBusy) return;
    final day = days[idx];
    if (!day.itemIds.contains(garmentId)) return;
    _preEditDaySnapshot ??= day;
    _editingDayIndex ??= idx;
    _addingCategory = null;
    _editingGarmentId = garmentId;
    _errorMessage = null;
    notifyListeners();
  }

  void startAddingGarment({String? category}) {
    final days = _activeDays;
    final idx = _activeDayIndex;
    if (days == null || idx < 0 || idx >= days.length || isBusy) return;
    final day = days[idx];
    if (day.itemIds.length >= maxOutfitItems) {
      _noticeMessage = 'Mỗi bộ tối đa $maxOutfitItems món.';
      notifyListeners();
      return;
    }
    _preEditDaySnapshot ??= day;
    _editingDayIndex ??= idx;
    var chosen = category;
    if (chosen == null) {
      for (final cat in addCategoryOrder) {
        if (addCandidatesFor(cat).isNotEmpty) {
          chosen = cat;
          break;
        }
      }
      chosen ??= 'outerwear';
    }
    _editingGarmentId = null;
    _addingCategory = chosen;
    _errorMessage = null;
    notifyListeners();
  }

  void selectAddCategory(String category) {
    if (_addingCategory == category) return;
    _addingCategory = category;
    notifyListeners();
  }

  void replaceGarmentInSelectedDay(String oldId, String newId) {
    if (oldId == newId) return;
    final days = _activeDays;
    final dayIdx = _activeDayIndex;
    if (days == null || dayIdx < 0 || dayIdx >= days.length) return;
    if (!itemsById.containsKey(newId)) return;
    final day = days[dayIdx];
    final idx = day.itemIds.indexOf(oldId);
    if (idx == -1) return;

    final nextIds = [...day.itemIds];
    nextIds[idx] = newId;
    _updateEditedDay(nextIds);
    _editingGarmentId = newId;
    _addingCategory = null;
    _hasPendingInlineSave = true;
    notifyListeners();
  }

  void addGarmentToSelectedDay(String garmentId) {
    final days = _activeDays;
    final dayIdx = _activeDayIndex;
    if (days == null || dayIdx < 0 || dayIdx >= days.length) return;
    if (!itemsById.containsKey(garmentId)) return;
    final day = days[dayIdx];
    if (day.itemIds.length >= maxOutfitItems || day.itemIds.contains(garmentId)) return;

    final nextIds = [...day.itemIds, garmentId];
    _updateEditedDay(nextIds);
    _editingGarmentId = garmentId;
    _addingCategory = null;
    _hasPendingInlineSave = true;
    notifyListeners();
  }

  void removeGarmentFromSelectedDay(String garmentId) {
    if (!canRemoveGarmentFromSelectedDay(garmentId)) return;
    final days = _activeDays;
    final dayIdx = _activeDayIndex;
    if (days == null || dayIdx < 0 || dayIdx >= days.length) return;
    final nextIds = days[dayIdx].itemIds
        .where((id) => id != garmentId)
        .toList();
    _updateEditedDay(nextIds);
    _editingGarmentId = nextIds.first;
    _addingCategory = null;
    _hasPendingInlineSave = true;
    notifyListeners();
  }

  void cancelInlineEdit() {
    final snapshot = _preEditDaySnapshot;
    final dayIdx = _editingDayIndex;
    if (_mode == PlannerMode.travel) {
      final travel = _travelPlan;
      if (snapshot != null &&
          dayIdx != null &&
          travel != null &&
          dayIdx >= 0 &&
          dayIdx < travel.days.length) {
        final days = [...travel.days];
        days[dayIdx] = snapshot;
        final stats = recomputePackingStats(
          days: days,
          checkedItemIds: travel.checkedItemIds,
          itemsById: itemsById,
        );
        _travelPlan = travel.copyWith(
          days: days,
          packedItemIds: stats.packedItemIds,
          checkedItemIds: stats.checkedItemIds,
          totalOutfitSlots: stats.totalOutfitSlots,
          savedItemCount: stats.savedItemCount,
        );
      }
      _clearInlineEditState();
      notifyListeners();
      return;
    }

    final current = plan;
    if (snapshot != null &&
        dayIdx != null &&
        current != null &&
        dayIdx >= 0 &&
        dayIdx < current.days.length) {
      final days = [...current.days];
      days[dayIdx] = snapshot;
      final restored = current.copyWith(days: days);
      if (_draftPlan != null) {
        _draftPlan = restored;
      } else {
        _savedPlan = restored;
      }
    }
    _clearInlineEditState();
    notifyListeners();
  }

  Future<bool> finishInlineEdit() async {
    if (_mode == PlannerMode.travel) {
      final shouldPersistTravel = _hasPendingInlineSave && _travelPlan != null;
      final targetTravel = _travelPlan;
      final uid = _uid;
      _clearInlineEditState();
      if (!shouldPersistTravel || uid == null || targetTravel == null) {
        notifyListeners();
        return true;
      }
      _isMutating = true;
      _errorMessage = null;
      notifyListeners();
      try {
        await _repository.savePackingPlan(uid, targetTravel);
        if (_uid == uid) {
          _noticeMessage = 'Đã lưu bộ phối và cập nhật ngăn xếp đồ.';
        }
        return true;
      } catch (_) {
        if (_uid == uid) {
          _errorMessage =
              'Chưa lưu được chỉnh sửa vali lên đám mây. Vui lòng thử lại.';
        }
        return false;
      } finally {
        if (_uid == uid) {
          _isMutating = false;
          notifyListeners();
        }
      }
    }

    final shouldPersist = _hasPendingInlineSave && _draftPlan == null && _savedPlan != null;
    final targetPlan = _savedPlan;
    final uid = _uid;
    _clearInlineEditState();
    if (!shouldPersist || uid == null || targetPlan == null) {
      notifyListeners();
      return true;
    }

    _isMutating = true;
    _errorMessage = null;
    notifyListeners();
    try {
      await _repository.savePlan(uid, targetPlan);
      if (_uid == uid) {
        _noticeMessage = 'Đã lưu bộ phối đã chỉnh tay.';
      }
      return true;
    } catch (_) {
      if (_uid == uid) {
        _errorMessage = 'Chưa lưu được chỉnh sửa lên đám mây. Vui lòng thử lại.';
      }
      return false;
    } finally {
      if (_uid == uid) {
        _isMutating = false;
        notifyListeners();
      }
    }
  }

  void _updateEditedDay(List<String> nextIds) {
    if (_mode == PlannerMode.travel) {
      final travel = _travelPlan!;
      final day = travel.days[_selectedTravelDay];
      final updatedDay = day.copyWith(
        look: OutfitLook(
          itemIds: nextIds,
          explanation: '',
          styleBadges: const [],
        ),
        hasAdjacentRepeat: false,
        isManuallyEdited: true,
        clearWornAt: true,
      );
      final days = [...travel.days];
      days[_selectedTravelDay] = updatedDay;
      final stats = recomputePackingStats(
        days: days,
        checkedItemIds: travel.checkedItemIds,
        itemsById: itemsById,
      );
      _travelPlan = travel.copyWith(
        days: days,
        packedItemIds: stats.packedItemIds,
        checkedItemIds: stats.checkedItemIds,
        totalOutfitSlots: stats.totalOutfitSlots,
        savedItemCount: stats.savedItemCount,
      );
      return;
    }

    final current = plan!;
    final day = current.days[_selectedDay];
    final updatedDay = day.copyWith(
      look: OutfitLook(
        itemIds: nextIds,
        explanation: '',
        styleBadges: const [],
      ),
      hasAdjacentRepeat: false,
      isManuallyEdited: true,
      clearWornAt: true,
    );
    final days = [...current.days];
    days[_selectedDay] = updatedDay;
    final updatedPlan = current.copyWith(days: days);
    if (_draftPlan != null) {
      _draftPlan = updatedPlan;
    } else {
      _savedPlan = updatedPlan;
    }
  }

  void _clearInlineEditState() {
    _editingGarmentId = null;
    _addingCategory = null;
    _preEditDaySnapshot = null;
    _editingDayIndex = null;
    _hasPendingInlineSave = false;
  }

  // ───────────── Đã mặc ─────────────

  Future<void> markDayWorn(int index) async {
    final uid = _uid;
    final current = _savedPlan;
    if (uid == null || hasUnsavedDraft || current == null || index < 0 || index >= current.days.length || isBusy) {
      return;
    }
    final day = current.days[index];
    if (day.wornAt != null) return;
    final ids = day.pruned(validItemIds)?.itemIds;
    if (ids == null) {
      _errorMessage = 'Bộ này có món đã bị xóa khỏi tủ nên chưa thể ghi nhận.';
      notifyListeners();
      return;
    }

    final now = DateTime.now();
    final days = [...current.days];
    days[index] = day.copyWith(wornAt: now);
    await _commitWorn(uid, ids, plan: current.copyWith(days: days));
  }

  Future<void> markQuickWorn(OutfitLook look) async {
    final uid = _uid;
    if (uid == null || isBusy || isQuickWorn(look)) return;
    final ids = look.itemIds;
    if (ids.length < 2 || !ids.every(validItemIds.contains)) return;
    if (await _commitWorn(uid, ids)) _quickWorn.add(outfitKey(look.itemIds));
    notifyListeners();
  }

  Future<bool> _commitWorn(String uid, List<String> ids, {WeeklyPlan? plan}) async {
    final liked = [ids, ..._memory.likedOutfits.where((e) => !sameIdSet(e, ids))];
    final memory = _memory
        .copyWith(
          likedOutfits: liked,
          avoidedItemIds: _memory.avoidedItemIds.where((e) => !ids.contains(e)).toList(),
        )
        .sanitized(validItemIds);

    _isMutating = true;
    _errorMessage = null;
    notifyListeners();
    try {
      await _repository.commitWorn(uid, garmentIds: ids, memory: memory, plan: plan);
      if (_uid != uid) return false;
      _memory = memory;
      if (plan != null) _savedPlan = plan;
      _noticeMessage = 'Đã ghi nhận lượt mặc hôm nay.';
      return true;
    } catch (_) {
      if (_uid == uid) _errorMessage = 'Không thể ghi nhận lượt mặc lúc này. Vui lòng thử lại.';
      return false;
    } finally {
      if (_uid == uid) {
        _isMutating = false;
        notifyListeners();
      }
    }
  }

  // ───────────── Phối nhanh hôm nay ─────────────

  void requestQuickSuggestionForGarment(GarmentItem item) {
    final prompt = 'Ưu tiên phối chiếc ${item.name}';
    _quickPreferences = prompt.length > 500 ? prompt.substring(0, 500) : prompt;
    _analysis = null;
    _quickOutfits = const [];
    _quickExcluded.clear();
    _quickError = null;
    _quickNotice = null;
    _pendingQuickOpen = true;
    notifyListeners();
  }

  bool consumePendingQuickOpen() {
    if (!_pendingQuickOpen) return false;
    _pendingQuickOpen = false;
    return true;
  }

  void setQuickOccasion(String value) {
    if (value == _quickOccasion) return;
    _quickOccasion = value;
    _analysis = null; // token gắn với dịp mặc nên phải xác nhận lại
    notifyListeners();
  }

  void setQuickPreferences(String value) {
    final text = value.length > 500 ? value.substring(0, 500) : value;
    if (text == _quickPreferences) return;
    _quickPreferences = text;
    _analysis = null;
    notifyListeners();
  }

  /// Bước 1: Backend hiểu mong muốn tiếng Việt và trả thẻ xác nhận.
  Future<void> analyzeQuick() async {
    final uid = _uid;
    final text = _quickPreferences.trim();
    if (uid == null || _isQuickBusy || text.isEmpty) return;
    if (!canMakeOutfit) {
      _quickError = missingItemsMessage;
      notifyListeners();
      return;
    }
    _isQuickBusy = true;
    _quickError = null;
    _quickNotice = null;
    notifyListeners();
    try {
      final result = await _service.analyzePreferences(
        context: _context(),
        occasion: _quickOccasion,
        preferences: text,
      );
      if (_uid == uid) _analysis = result;
    } catch (e) {
      if (_uid == uid) _quickError = _message(e);
    } finally {
      if (_uid == uid) {
        _isQuickBusy = false;
        notifyListeners();
      }
    }
  }

  /// Bước 2 (hoặc gọi thẳng khi không có mong muốn riêng).
  Future<void> suggestQuick({bool more = false}) async {
    final uid = _uid;
    if (uid == null || _isQuickBusy) return;
    final text = _quickPreferences.trim();
    final analysis = _analysis;
    if (text.isNotEmpty && (analysis == null || analysis.needsClarification)) return;
    if (!canMakeOutfit) {
      _quickError = missingItemsMessage;
      notifyListeners();
      return;
    }

    if (more) {
      for (final look in _quickOutfits) {
        final main = _mainIds(look.itemIds);
        if (main != null && !_quickExcluded.any((e) => sameIdSet(e, main))) {
          _quickExcluded.add(main);
        }
      }
      while (_quickExcluded.length > maxQuickExcluded) {
        _quickExcluded.removeAt(0);
      }
    }

    _isQuickBusy = true;
    _quickError = null;
    _quickNotice = null;
    notifyListeners();
    try {
      final result = await _service.suggest(
        context: _context(),
        occasion: _quickOccasion,
        preferences: text,
        confirmationToken: text.isEmpty ? null : analysis!.confirmationToken,
        excluded: [..._quickExcluded],
      );
      if (_uid != uid) return;
      final valid = validItemIds;
      final outfits = result.outfits
          .where((look) => look.itemIds.length >= 2 && look.itemIds.every(valid.contains))
          .toList();
      if (outfits.isEmpty) {
        _quickNotice = result.notice ?? 'Không còn bộ mới phù hợp. Hãy thêm món vào tủ hoặc đổi mong muốn.';
      } else {
        _quickOutfits = outfits;
        _quickNotice = result.notice;
      }
    } on ClosetApiException catch (e) {
      if (_uid == uid) {
        if (e.statusCode == 409) _analysis = null;
        _quickError = e.message;
      }
    } catch (_) {
      if (_uid == uid) _quickError = 'Có lỗi xảy ra. Vui lòng thử lại.';
    } finally {
      if (_uid == uid) {
        _isQuickBusy = false;
        notifyListeners();
      }
    }
  }

  void resetQuick() {
    _analysis = null;
    _quickOutfits = const [];
    _quickExcluded.clear();
    _quickError = null;
    _quickNotice = null;
    notifyListeners();
  }

  // ───────────── Tiện ích ─────────────

  /// Backend chỉ nhận bộ loại trừ gồm 2–3 món chính hợp lệ.
  List<String>? _mainIds(List<String> ids) {
    final byId = itemsById;
    final main = ids.where((id) => _mainCategories.contains(byId[id]?.category)).toSet().toList();
    if (main.length < 2 || main.length > 3) return null;
    final cats = main.map((id) => byId[id]!.category).toList();
    final dress = main.length == 2 && cats.contains('dress') && cats.contains('shoes');
    final separates = cats.contains('top') &&
        (cats.contains('pants') || cats.contains('skirt')) &&
        (main.length == 2 || cats.contains('shoes'));
    return dress || separates ? main : null;
  }

  List<List<String>> _validSets(List<List<String>> sets, Set<String> valid) => [
    for (final ids in sets)
      if (ids.length >= 2 && ids.length <= 6 && ids.every(valid.contains)) ids,
  ];

  List<List<String>> _capLast(List<List<String>> sets, int max) =>
      sets.length <= max ? sets : sets.sublist(sets.length - max);
}
