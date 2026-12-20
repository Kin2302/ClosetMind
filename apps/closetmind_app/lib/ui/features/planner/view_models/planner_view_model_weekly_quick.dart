part of 'planner_view_model.dart';

extension PlannerViewModelWeeklyQuick on PlannerViewModel {
  // ───────────── Lịch tuần ─────────────

  Future<void> generateWeek({DateTime? now}) async {
    final uid = _uid;
    if (uid == null || isBusy) return;
    if (!canMakeOutfit) {
      _errorMessage = PlannerViewModel.missingItemsMessage;
      _notify();
      return;
    }

    final today = now ?? DateTime.now();
    final fallbackNote = _note.trim();
    _clearInlineEditState();
    _isGenerating = true;
    _errorMessage = null;
    _noticeMessage = null;
    _notify();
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
              anchorItemIds: _sanitizeAnchors(_dayOverrides[i].anchorItemIds),
            ),
        ],
      );
      if (_uid != uid) return;
      if (result.days.isEmpty) {
        _errorMessage = 'AI chưa phối được lịch lần này. Hãy thử lại.';
        return;
      }
      _draftPlan = WeeklyPlan(
        days: result.days,
        notice: result.notice,
        createdAt: today,
      );
      _selectedDay = 0;
      _noticeMessage = result.notice;
      _weeklyUnderstood = result.understood;
      _weeklyMissingItems = result.missingItems;
      _weeklyExhaustedDayIndex = null;
    } catch (e) {
      if (_uid == uid) _errorMessage = _message(e);
    } finally {
      if (_uid == uid) {
        _isGenerating = false;
        _notify();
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
    _notify();
    final echoKey = jsonEncode(draft.toMap());
    _pendingPlanEchoes.add(echoKey);
    if (_pendingPlanEchoes.length > 20) _pendingPlanEchoes.removeAt(0);
    try {
      await _repository.savePlan(uid, draft);
      if (_uid != uid) return false;
      _savedPlan = draft;
      _lastRemotePlan = draft;
      _pendingRemotePlan = null;
      _hasPendingRemotePlan = false;
      _draftPlan = null;
      _noticeMessage = 'Đã lưu lịch phối tuần.';
      return true;
    } catch (_) {
      _pendingPlanEchoes.remove(echoKey);
      if (_uid == uid) {
        _errorMessage =
            'Chưa lưu được lịch lên đám mây. Bạn có thể bấm Lưu lại.';
      }
      return false;
    } finally {
      if (_uid == uid) {
        _isSavingDraft = false;
        _notify();
      }
    }
  }

  void discardDraftPlan() {
    if (_draftPlan == null || isBusy) return;
    _clearInlineEditState();
    _draftPlan = null;
    _weeklyExhaustedDayIndex = null;
    _selectedDay = _todayIndex(_savedPlan);
    _errorMessage = null;
    _noticeMessage = _savedPlan != null
        ? 'Đã hủy bản nháp và giữ lại lịch trước đó.'
        : 'Đã hủy bản nháp.';
    _notify();
  }

  Future<void> swapDay(int index, {bool resetSkipped = false}) async {
    final uid = _uid;
    final current = plan;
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
      _errorMessage = 'Bộ này có món đã bị xóa khỏi tủ. Hãy tạo lại lịch tuần.';
      _notify();
      return;
    }

    _clearInlineEditState();
    _swappingIndex = index;
    _errorMessage = null;
    _noticeMessage = null;
    _notify();
    final baseSkipped = resetSkipped ? const <List<String>>[] : day.skippedOutfits;
    try {
      final result = await _service.swapDay(
        context: _context(),
        target: day,
        excluded: _validSets(baseSkipped, valid),
        previousDayItemIds: index > 0
            ? current.days[index - 1].pruned(valid)?.itemIds
            : null,
        nextDayItemIds: index < current.days.length - 1
            ? current.days[index + 1].pruned(valid)?.itemIds
            : null,
      );
      if (_uid != uid) return;
      if (result.understood.isNotEmpty) {
        _weeklyUnderstood = result.understood;
      }
      if (result.missingItems.isNotEmpty) {
        _weeklyMissingItems = result.missingItems;
      }
      final next = result.day;
      if (isExhaustedStatus(result.status) || next == null) {
        _weeklyExhaustedDayIndex = index;
        _noticeMessage =
            result.notice ?? 'Không còn bộ mới phù hợp cho ngày này.';
        return;
      }
      _weeklyExhaustedDayIndex = null;
      final skipped = _capLast(
        [...baseSkipped, day.itemIds],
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
        _notify();
      }
    }
  }

  Future<void> applyQuickToSelectedDay(OutfitLook look) async {
    final uid = _uid;
    final current = plan;
    if (uid == null || current == null || _selectedDay >= current.days.length) {
      return;
    }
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
      _notify();
      return;
    }
    _savedPlan = updated;
    _notify();
    await _persistPlan(uid, updated);
  }

  Future<void> _persistPlan(String uid, WeeklyPlan target) async {
    final echoKey = jsonEncode(target.toMap());
    _pendingPlanEchoes.add(echoKey);
    if (_pendingPlanEchoes.length > 20) _pendingPlanEchoes.removeAt(0);
    try {
      await _repository.savePlan(uid, target);
      if (_uid == uid) {
        _lastRemotePlan = target;
      }
    } catch (_) {
      _pendingPlanEchoes.remove(echoKey);
      if (_uid == uid) {
        _errorMessage = 'Đã phối xong nhưng chưa lưu được lịch lên đám mây.';
      }
    }
  }

  // ───────────── Đã mặc ─────────────

  Future<void> markDayWorn(int index) async {
    final uid = _uid;
    final current = _savedPlan;
    if (uid == null ||
        hasUnsavedDraft ||
        current == null ||
        index < 0 ||
        index >= current.days.length ||
        isBusy) {
      return;
    }
    final day = current.days[index];
    if (day.wornAt != null) return;
    final ids = day.pruned(validItemIds)?.itemIds;
    if (ids == null) {
      _errorMessage = 'Bộ này có món đã bị xóa khỏi tủ nên chưa thể ghi nhận.';
      _notify();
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
    if (ids.isEmpty || !ids.every(validItemIds.contains)) return;
    if (await _commitWorn(uid, ids)) _quickWorn.add(outfitKey(look.itemIds));
    _notify();
  }

  Future<bool> _commitWorn(
    String uid,
    List<String> ids, {
    WeeklyPlan? plan,
  }) async {
    final liked = [
      ids,
      ..._memory.likedOutfits.where((e) => !sameIdSet(e, ids)),
    ];
    final memory = _memory
        .copyWith(
          likedOutfits: liked,
          avoidedItemIds:
              _memory.avoidedItemIds.where((e) => !ids.contains(e)).toList(),
        )
        .sanitized(validItemIds);

    _isMutating = true;
    _errorMessage = null;
    _notify();
    try {
      await _repository.commitWorn(
        uid,
        garmentIds: ids,
        memory: memory,
        plan: plan,
      );
      if (_uid != uid) return false;
      _memory = memory;
      if (plan != null) _savedPlan = plan;
      _noticeMessage = 'Đã ghi nhận lượt mặc hôm nay.';
      return true;
    } catch (_) {
      if (_uid == uid) {
        _errorMessage = 'Không thể ghi nhận lượt mặc lúc này. Vui lòng thử lại.';
      }
      return false;
    } finally {
      if (_uid == uid) {
        _isMutating = false;
        _notify();
      }
    }
  }

  // ───────────── Phối nhanh hôm nay ─────────────

  void _resetQuickSessionResults() {
    _quickOutfits = const [];
    _quickExcluded.clear();
    _quickUnderstood = const [];
    _quickMissingItems = const [];
    _quickExhausted = false;
    _quickError = null;
    _quickNotice = null;
  }

  void requestQuickSuggestionForGarment(GarmentItem item) {
    _quickAnchorItemIds = isEmbeddableCategory(item.category)
        ? [item.id]
        : const [];
    _quickPreferences = '';
    _resetQuickSessionResults();
    _pendingQuickOpen = true;
    _notify();
  }

  void toggleQuickAnchorItem(String itemId) {
    final next = [..._quickAnchorItemIds];
    if (!next.remove(itemId)) {
      if (next.length >= 2) return;
      next.add(itemId);
    }
    _quickAnchorItemIds = _sanitizeAnchors(next);
    _resetQuickSessionResults();
    _notify();
  }

  void clearQuickAnchorItems() {
    if (_quickAnchorItemIds.isEmpty) return;
    _quickAnchorItemIds = const [];
    _resetQuickSessionResults();
    _notify();
  }

  bool consumePendingQuickOpen() {
    if (!_pendingQuickOpen) return false;
    _pendingQuickOpen = false;
    return true;
  }

  void setQuickOccasion(String value) {
    if (value == _quickOccasion) return;
    _quickOccasion = value;
    _resetQuickSessionResults();
    _notify();
  }

  void setQuickPreferences(String value) {
    final text = value.length > 500 ? value.substring(0, 500) : value;
    if (text == _quickPreferences) return;
    _quickPreferences = text;
    _resetQuickSessionResults();
    _notify();
  }

  /// Phối nhanh 1 bước qua Lõi AI mới.
  Future<void> suggestQuick({bool more = false}) async {
    final uid = _uid;
    if (uid == null || _isQuickBusy) return;
    final text = _quickPreferences.trim();
    if (!canMakeOutfit) {
      _quickError = PlannerViewModel.missingItemsMessage;
      _notify();
      return;
    }

    if (more) {
      for (final look in _quickOutfits) {
        final main = _mainIds(look.itemIds);
        if (main != null && !_quickExcluded.any((e) => sameIdSet(e, main))) {
          _quickExcluded.add(main);
        }
      }
      while (_quickExcluded.length > PlannerViewModel.maxQuickExcluded) {
        _quickExcluded.removeAt(0);
      }
    } else {
      _quickExcluded.clear();
      _quickExhausted = false;
    }

    _isQuickBusy = true;
    _quickError = null;
    _quickNotice = null;
    _notify();
    try {
      final result = await _service.suggest(
        context: _context(),
        occasion: _quickOccasion,
        preferences: text,
        anchorItemIds: _sanitizeAnchors(_quickAnchorItemIds),
        excluded: [..._quickExcluded],
      );
      if (_uid != uid) return;
      final valid = validItemIds;
      final outfits = result.outfits
          .where(
            (look) => look.itemIds.isNotEmpty && look.itemIds.every(valid.contains),
          )
          .toList();
      _quickUnderstood = result.understood;
      _quickMissingItems = result.missingItems;
      final exhausted =
          isExhaustedStatus(result.status) ||
          (outfits.isEmpty && _quickExcluded.isNotEmpty);
      if (exhausted) {
        _quickExhausted = true;
        _quickOutfits = const [];
        _quickNotice = result.notice;
      } else if (outfits.isEmpty) {
        _quickExhausted = false;
        _quickOutfits = const [];
        _quickNotice = result.notice ??
            'Không còn bộ mới phù hợp. Hãy thêm món vào tủ hoặc đổi mong muốn.';
      } else {
        _quickExhausted = false;
        _quickOutfits = outfits;
        _quickNotice = result.notice;
      }
    } on ClosetApiException catch (e) {
      if (_uid == uid) {
        _quickError = e.message;
      }
    } catch (_) {
      if (_uid == uid) _quickError = 'Có lỗi xảy ra. Vui lòng thử lại.';
    } finally {
      if (_uid == uid) {
        _isQuickBusy = false;
        _notify();
      }
    }
  }

  void resetQuick() {
    _resetQuickSessionResults();
    _notify();
  }

  /// Backend nhận bộ loại trừ gồm 1–3 món chính hợp lệ (hỗ trợ váy liền 1 món).
  List<String>? _mainIds(List<String> ids) {
    final byId = itemsById;
    final main = ids
        .where((id) => PlannerViewModel._mainCategories.contains(byId[id]?.category))
        .toSet()
        .toList();
    if (main.isEmpty || main.length > 3) return null;
    final cats = main.map((id) => byId[id]!.category).toList();
    final dress =
        cats.contains('dress') &&
        (main.length == 1 || (main.length == 2 && cats.contains('shoes')));
    final separates =
        cats.contains('top') &&
        (cats.contains('pants') || cats.contains('skirt')) &&
        (main.length == 2 || cats.contains('shoes'));
    return dress || separates ? main : null;
  }
}
