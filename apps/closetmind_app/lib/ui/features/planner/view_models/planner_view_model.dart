import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../../../data/repositories/planner_repository.dart';
import '../../../../data/services/closet_api_client.dart';
import '../../../../data/services/outfit_planner_service.dart';
import '../../../../domain/models/fashion_ai_models.dart';
import '../../../../domain/models/fitting_room_models.dart';
import '../../../../domain/models/garment_item.dart';
import '../../../../domain/models/planner_models.dart';
import '../../../../domain/models/travel_packing_models.dart';

part 'planner_view_model_inline_edit.dart';
part 'planner_view_model_travel.dart';
part 'planner_view_model_weekly_quick.dart';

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
      'Tủ chưa đủ nhóm: cần Áo + Quần/Chân váy hoặc Váy liền.';

  final PlannerRepository _repository;
  final OutfitPlannerService _service;

  String? _uid;
  List<GarmentItem> _items = const [];
  StyleMemory _memory = const StyleMemory();
  WeeklyPlan? _savedPlan;
  WeeklyPlan? _draftPlan;
  WeeklyPlan? _lastRemotePlan;
  WeeklyPlan? _pendingRemotePlan;
  bool _hasPendingRemotePlan = false;
  final List<String> _pendingMemoryEchoes = [];
  final List<String> _pendingPlanEchoes = [];
  int _selectedDay = 0;
  bool _isLoading = false;
  bool _memoryLoaded = false;
  bool _planLoaded = false;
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
  TravelPackingPlan? _pendingRemoteTravelPlan;
  bool _hasPendingRemoteTravelPlan = false;
  int _selectedTravelDay = 0;
  bool _isGeneratingTravel = false;
  int? _swappingTravelIndex;
  StreamSubscription<StyleMemory>? _memorySub;
  StreamSubscription<WeeklyPlan?>? _planSub;
  StreamSubscription<TravelPackingPlan?>? _packingSub;

  String _travelDestination = 'Đà Lạt';
  int _travelDayCount = 4;
  final List<PlannerDayOverride> _travelDayOverrides = List.generate(
    7,
    (_) => const PlannerDayOverride(occasion: 'casual'),
  );
  List<String> _travelConcepts = ['Cà phê gỗ Vintage'];
  String _travelUserNeeds = '';
  DateTime? _travelStartDate;
  String _travelPackingMode = kDefaultPackingMode;

  // Phối nhanh hôm nay & phản hồi Fashion AI (tạm thời trên màn hình, không lưu Firestore).
  String _quickOccasion = 'casual';
  String _quickPreferences = '';
  List<String> _quickAnchorItemIds = const [];
  List<OutfitLook> _quickOutfits = const [];
  final List<List<String>> _quickExcluded = [];
  List<String> _quickUnderstood = const [];
  List<MissingItemAlert> _quickMissingItems = const [];
  bool _quickExhausted = false;
  final Set<String> _quickWorn = {};
  bool _isQuickBusy = false;
  String? _quickError;
  String? _quickNotice;
  List<String> _weeklyUnderstood = const [];
  List<MissingItemAlert> _weeklyMissingItems = const [];
  int? _weeklyExhaustedDayIndex;
  List<String> _travelUnderstood = const [];
  List<MissingItemAlert> _travelMissingItems = const [];
  int? _travelExhaustedDayIndex;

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
  List<PlannerDayOverride> get travelDayOverrides =>
      List.unmodifiable(_travelDayOverrides);
  List<String> get travelConcepts => List.unmodifiable(_travelConcepts);
  String get travelUserNeeds => _travelUserNeeds;
  DateTime get travelStartDate {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final raw = _travelStartDate;
    if (raw == null) return today;
    final clean = DateTime(raw.year, raw.month, raw.day);
    return clean.isBefore(today) ? today : clean;
  }
  String get travelPackingMode => _travelPackingMode;

  String get quickOccasion => _quickOccasion;
  String get quickPreferences => _quickPreferences;
  List<String> get quickAnchorItemIds => List.unmodifiable(_quickAnchorItemIds);
  List<OutfitLook> get quickOutfits => _quickOutfits;
  List<String> get quickUnderstood => _quickUnderstood;
  List<MissingItemAlert> get quickMissingItems => _quickMissingItems;
  bool get quickExhausted => _quickExhausted;
  bool get isQuickBusy => _isQuickBusy;
  String? get quickError => _quickError;
  String? get quickNotice => _quickNotice;
  List<String> get weeklyUnderstood => _weeklyUnderstood;
  List<MissingItemAlert> get weeklyMissingItems => _weeklyMissingItems;
  int? get weeklyExhaustedDayIndex => _weeklyExhaustedDayIndex;
  List<String> get travelUnderstood => _travelUnderstood;
  List<MissingItemAlert> get travelMissingItems => _travelMissingItems;
  int? get travelExhaustedDayIndex => _travelExhaustedDayIndex;

  CityOption? get city => PlannerCatalog.cityById(_memory.cityId);

  /// Cần Áo + (Quần|Chân váy) hoặc Váy liền — khớp luật Backend.
  bool get canMakeOutfit {
    final cats = _items.map((e) => e.category).toSet();
    final hasBottom = cats.contains('pants') || cats.contains('skirt');
    return (cats.contains('top') && hasBottom) || cats.contains('dress');
  }

  bool isDayWorn(int index) {
    final current = plan;
    return current != null && index < current.days.length && current.days[index].wornAt != null;
  }

  bool isQuickWorn(OutfitLook look) => _quickWorn.contains(outfitKey(look.itemIds));

  bool isLiked(Iterable<String> ids) => _memory.isLiked(ids);

  // ───────────── Vòng đời ─────────────

  Future<void> detachRealtime() async {
    final subs = [_memorySub, _planSub, _packingSub];
    _memorySub = null;
    _planSub = null;
    _packingSub = null;
    await Future.wait(
      subs.whereType<StreamSubscription<dynamic>>().map((s) => s.cancel()),
    );
  }

  void bindUser(String? uid) {
    if (_uid == uid) {
      if (uid != null &&
          (_memorySub == null || _planSub == null || _packingSub == null)) {
        _attachRealtime(uid);
      }
      return;
    }
    _uid = uid;
    unawaited(detachRealtime());
    _memory = const StyleMemory();
    _savedPlan = null;
    _draftPlan = null;
    _lastRemotePlan = null;
    _pendingRemotePlan = null;
    _hasPendingRemotePlan = false;
    _pendingMemoryEchoes.clear();
    _pendingPlanEchoes.clear();
    _travelPlan = null;
    _pendingRemoteTravelPlan = null;
    _hasPendingRemoteTravelPlan = false;
    _selectedTravelDay = 0;
    _isGeneratingTravel = false;
    _swappingTravelIndex = null;
    _isSavingDraft = false;
    _pendingQuickOpen = false;
    _selectedDay = 0;
    _errorMessage = null;
    _noticeMessage = null;
    _clearInlineEditState();
    _quickAnchorItemIds = const [];
    _quickOutfits = const [];
    _quickExcluded.clear();
    _quickUnderstood = const [];
    _quickMissingItems = const [];
    _quickExhausted = false;
    _quickWorn.clear();
    _quickError = null;
    _quickNotice = null;
    _weeklyUnderstood = const [];
    _weeklyMissingItems = const [];
    _weeklyExhaustedDayIndex = null;
    _travelUnderstood = const [];
    _travelMissingItems = const [];
    _travelExhaustedDayIndex = null;
    _memoryLoaded = false;
    _planLoaded = false;
    _isLoading = uid != null;
    notifyListeners();
    if (uid != null) {
      _attachRealtime(uid);
    }
  }

  void _attachRealtime(String uid) {
    try {
      _memorySub ??= _repository.watchStyleMemory(uid).listen(
        (incoming) {
          if (_uid != uid) return;
          final key = jsonEncode(incoming.toMap());
          final echoIdx = _pendingMemoryEchoes.indexOf(key);
          if (echoIdx != -1) {
            _pendingMemoryEchoes.removeRange(0, echoIdx + 1);
            _memoryLoaded = true;
            _syncInitialLoading();
            return;
          }
          _memory = incoming;
          _memoryLoaded = true;
          _syncInitialLoading();
          notifyListeners();
        },
        onError: (_) {
          if (_uid != uid) return;
          _memoryLoaded = true;
          _syncInitialLoading();
          _errorMessage ??=
              'Không thể tải lịch tuần đã lưu. Vui lòng kiểm tra kết nối mạng.';
          notifyListeners();
        },
      );
    } catch (_) {
      _memoryLoaded = true;
      _syncInitialLoading();
    }

    try {
      _planSub ??= _repository.watchPlan(uid).listen(
        (incoming) => _handleRemoteWeeklyPlan(uid, incoming),
        onError: (_) {
          if (_uid != uid) return;
          _planLoaded = true;
          _syncInitialLoading();
          _errorMessage ??=
              'Không thể tải lịch tuần đã lưu. Vui lòng kiểm tra kết nối mạng.';
          notifyListeners();
        },
      );
    } catch (_) {
      _planLoaded = true;
      _syncInitialLoading();
    }

    try {
      _packingSub ??= _repository.watchPackingPlan(uid).listen(
        (incoming) {
          if (_uid != uid) return;
          if (isInlineEditing && _mode == PlannerMode.travel) {
            _pendingRemoteTravelPlan = incoming;
            _hasPendingRemoteTravelPlan = true;
            return;
          }
          _pendingRemoteTravelPlan = null;
          _hasPendingRemoteTravelPlan = false;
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

  void _syncInitialLoading() {
    if (_isLoading && _memoryLoaded && _planLoaded) {
      _isLoading = false;
    }
  }

  static bool _sameWeeklyPlan(WeeklyPlan? a, WeeklyPlan? b) {
    if (identical(a, b)) return true;
    if (a == null || b == null) return false;
    return jsonEncode(a.toMap()) == jsonEncode(b.toMap());
  }

  void _handleRemoteWeeklyPlan(String uid, WeeklyPlan? incoming) {
    if (_uid != uid) return;
    if (incoming != null) {
      final key = jsonEncode(incoming.toMap());
      final echoIdx = _pendingPlanEchoes.indexOf(key);
      if (echoIdx != -1) {
        _pendingPlanEchoes.removeRange(0, echoIdx + 1);
        _lastRemotePlan = incoming;
        _planLoaded = true;
        _syncInitialLoading();
        return;
      }
    }
    final wasLoaded = _planLoaded;
    final changedFromLastRemote = !_sameWeeklyPlan(_lastRemotePlan, incoming);
    _lastRemotePlan = incoming;
    _planLoaded = true;
    _syncInitialLoading();

    if (isInlineEditing && _mode == PlannerMode.weekly && _draftPlan == null) {
      _pendingRemotePlan = incoming;
      _hasPendingRemotePlan = true;
      if (wasLoaded && changedFromLastRemote) {
        _noticeMessage = 'Lịch tuần vừa được cập nhật từ thiết bị khác.';
      }
      notifyListeners();
      return;
    }

    if (_draftPlan != null) {
      _savedPlan = incoming;
      if (wasLoaded && changedFromLastRemote) {
        _noticeMessage = 'Lịch tuần vừa được cập nhật từ thiết bị khác.';
      }
      notifyListeners();
      return;
    }

    _pendingRemotePlan = null;
    _hasPendingRemotePlan = false;
    _savedPlan = incoming;
    if (!wasLoaded) {
      _selectedDay = _todayIndex(incoming);
    } else if (incoming == null || incoming.days.isEmpty) {
      _selectedDay = 0;
    } else if (_selectedDay >= incoming.days.length) {
      _selectedDay = incoming.days.length - 1;
    }
    notifyListeners();
  }

  @override
  void dispose() {
    unawaited(detachRealtime());
    super.dispose();
  }

  void updateItems(List<GarmentItem> items) {
    if (identical(items, _items)) return;
    _items = items;
    notifyListeners();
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

  void setDayOverride(
    int index, {
    String? occasion,
    String? note,
    List<String>? anchorItemIds,
  }) {
    if (index < 0 || index >= _dayOverrides.length) return;
    final current = _dayOverrides[index];
    final nextNote = note == null
        ? current.note
        : (note.length > 120 ? note.substring(0, 120) : note);
    _dayOverrides[index] = current.copyWith(
      occasion: occasion ?? current.occasion,
      note: nextNote,
      anchorItemIds: anchorItemIds == null
          ? null
          : _sanitizeAnchors(anchorItemIds),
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

  void selectDay(int index) {
    final current = plan;
    if (current == null || index < 0 || index >= current.days.length) return;
    if (_selectedDay == index) return;
    if (isInlineEditing) {
      finishInlineEdit();
    }
    _selectedDay = index;
    _weeklyExhaustedDayIndex = null;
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

  Future<void> setGenderPreference(String value) {
    if (!PlannerCatalog.genderPreferences.containsKey(value) ||
        value == _memory.genderPreference) {
      return Future.value();
    }
    return _commitMemory(_memory.copyWith(genderPreference: value));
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
    if (ids.isEmpty) return Future.value();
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
    final echoKey = jsonEncode(_memory.toMap());
    _pendingMemoryEchoes.add(echoKey);
    if (_pendingMemoryEchoes.length > 20) _pendingMemoryEchoes.removeAt(0);
    try {
      await _repository.saveStyleMemory(uid, _memory);
    } catch (_) {
      _pendingMemoryEchoes.remove(echoKey);
      _errorMessage = 'Chưa lưu được Gu thời trang. Vui lòng thử lại.';
      notifyListeners();
    }
  }

  // ───────────── Tiện ích dùng chung ─────────────

  void _notify() => notifyListeners();

  PlannerContext _context() => PlannerContext(
    items: _items,
    stylePreset: _memory.stylePreset,
    styleMemory: _memory,
    location: city,
  );

  String _message(Object error) => error is ClosetApiException
      ? error.message
      : 'Có lỗi xảy ra. Vui lòng thử lại.';

  List<List<String>> _validSets(List<List<String>> sets, Set<String> valid) {
    final byId = itemsById;
    return [
      for (final ids in sets)
        if (ids.isNotEmpty &&
            ids.length <= 6 &&
            ids.every(
              (id) =>
                  valid.contains(id) &&
                  isEmbeddableCategory(byId[id]?.category ?? ''),
            ))
          ids,
    ];
  }

  List<String> _sanitizeAnchors(Iterable<String> raw) {
    final byId = itemsById;
    final out = <String>[];
    for (final id in raw) {
      if (out.contains(id)) continue;
      final item = byId[id];
      if (item == null || !isEmbeddableCategory(item.category)) continue;
      out.add(id);
      if (out.length >= 2) break;
    }
    return List.unmodifiable(out);
  }

  List<List<String>> _capLast(List<List<String>> sets, int max) =>
      sets.length <= max ? sets : sets.sublist(sets.length - max);
}
