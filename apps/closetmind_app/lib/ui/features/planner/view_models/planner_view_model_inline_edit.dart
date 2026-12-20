part of 'planner_view_model.dart';

extension PlannerViewModelInlineEdit on PlannerViewModel {
  // ───────────── Inline Tap-to-Swap ─────────────

  List<WeeklyDayPlan>? get _activeDays =>
      _mode == PlannerMode.travel ? _travelPlan?.days : plan?.days;

  int get _activeDayIndex =>
      _mode == PlannerMode.travel ? _selectedTravelDay : _selectedDay;

  bool isValidOutfitIds(List<String> ids) {
    if (ids.isEmpty || ids.length > PlannerViewModel.maxOutfitItems) {
      return false;
    }
    final byId = itemsById;
    final cats = <String>{};
    for (final id in ids) {
      final item = byId[id];
      if (item == null) return false;
      cats.add(item.category);
    }
    final hasBottom = cats.contains('pants') || cats.contains('skirt');
    return (cats.contains('top') && hasBottom) || cats.contains('dress');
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
        .where(
          (e) =>
              e.category == target.category &&
              e.id != garmentId &&
              !dayIds.contains(e.id),
        )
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
    _notify();
  }

  void startAddingGarment({String? category}) {
    final days = _activeDays;
    final idx = _activeDayIndex;
    if (days == null || idx < 0 || idx >= days.length || isBusy) return;
    final day = days[idx];
    if (day.itemIds.length >= PlannerViewModel.maxOutfitItems) {
      _noticeMessage = 'Mỗi bộ tối đa ${PlannerViewModel.maxOutfitItems} món.';
      _notify();
      return;
    }
    _preEditDaySnapshot ??= day;
    _editingDayIndex ??= idx;
    var chosen = category;
    if (chosen == null) {
      for (final cat in PlannerViewModel.addCategoryOrder) {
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
    _notify();
  }

  void selectAddCategory(String category) {
    if (_addingCategory == category) return;
    _addingCategory = category;
    _notify();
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
    _notify();
  }

  void addGarmentToSelectedDay(String garmentId) {
    final days = _activeDays;
    final dayIdx = _activeDayIndex;
    if (days == null || dayIdx < 0 || dayIdx >= days.length) return;
    if (!itemsById.containsKey(garmentId)) return;
    final day = days[dayIdx];
    if (day.itemIds.length >= PlannerViewModel.maxOutfitItems ||
        day.itemIds.contains(garmentId)) {
      return;
    }

    final nextIds = [...day.itemIds, garmentId];
    _updateEditedDay(nextIds);
    _editingGarmentId = garmentId;
    _addingCategory = null;
    _hasPendingInlineSave = true;
    _notify();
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
    _notify();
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
      if (_hasPendingRemoteTravelPlan) {
        _applyPendingRemoteTravelPlan();
      }
      _notify();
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
    if (_draftPlan == null && _hasPendingRemotePlan) {
      _applyPendingRemotePlan();
    }
    _notify();
  }

  Future<bool> finishInlineEdit() async {
    if (_mode == PlannerMode.travel) {
      final shouldPersistTravel = _hasPendingInlineSave && _travelPlan != null;
      final targetTravel = _travelPlan;
      final uid = _uid;
      _clearInlineEditState();
      if (!shouldPersistTravel || uid == null || targetTravel == null) {
        if (_hasPendingRemoteTravelPlan) {
          _applyPendingRemoteTravelPlan();
        }
        _notify();
        return true;
      }
      _pendingRemoteTravelPlan = null;
      _hasPendingRemoteTravelPlan = false;
      _isMutating = true;
      _errorMessage = null;
      _notify();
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
          _notify();
        }
      }
    }

    final shouldPersist =
        _hasPendingInlineSave && _draftPlan == null && _savedPlan != null;
    final targetPlan = _savedPlan;
    final uid = _uid;
    _clearInlineEditState();
    if (!shouldPersist || uid == null || targetPlan == null) {
      if (_draftPlan == null && _hasPendingRemotePlan) {
        _applyPendingRemotePlan();
      }
      _notify();
      return true;
    }

    _pendingRemotePlan = null;
    _hasPendingRemotePlan = false;
    _isMutating = true;
    _errorMessage = null;
    _notify();
    final echoKey = jsonEncode(targetPlan.toMap());
    _pendingPlanEchoes.add(echoKey);
    if (_pendingPlanEchoes.length > 20) _pendingPlanEchoes.removeAt(0);
    try {
      await _repository.savePlan(uid, targetPlan);
      if (_uid == uid) {
        _lastRemotePlan = targetPlan;
        _noticeMessage = 'Đã lưu bộ phối đã chỉnh tay.';
      }
      return true;
    } catch (_) {
      _pendingPlanEchoes.remove(echoKey);
      if (_uid == uid) {
        _errorMessage = 'Chưa lưu được chỉnh sửa lên đám mây. Vui lòng thử lại.';
      }
      return false;
    } finally {
      if (_uid == uid) {
        _isMutating = false;
        _notify();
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

  void _applyPendingRemotePlan() {
    final next = _pendingRemotePlan;
    _pendingRemotePlan = null;
    _hasPendingRemotePlan = false;
    _savedPlan = next;
    if (next == null || next.days.isEmpty) {
      _selectedDay = 0;
    } else if (_selectedDay >= next.days.length) {
      _selectedDay = next.days.length - 1;
    }
  }

  void _applyPendingRemoteTravelPlan() {
    final next = _pendingRemoteTravelPlan;
    _pendingRemoteTravelPlan = null;
    _hasPendingRemoteTravelPlan = false;
    _travelPlan = next;
    if (next == null || next.days.isEmpty) {
      _selectedTravelDay = 0;
    } else if (_selectedTravelDay >= next.days.length) {
      _selectedTravelDay = next.days.length - 1;
    }
  }

  void _clearInlineEditState() {
    _editingGarmentId = null;
    _addingCategory = null;
    _preEditDaySnapshot = null;
    _editingDayIndex = null;
    _hasPendingInlineSave = false;
  }
}
