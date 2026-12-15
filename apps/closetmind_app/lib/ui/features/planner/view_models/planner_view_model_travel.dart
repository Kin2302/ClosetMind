part of 'planner_view_model.dart';

extension PlannerViewModelTravel on PlannerViewModel {
  // ───────────── Cấu hình & Vali du lịch AI ─────────────

  void setTravelDestination(String value) {
    _travelDestination = value.length > 120 ? value.substring(0, 120) : value;
    _notify();
  }

  void setTravelDayCount(int value) {
    final next = value.clamp(3, 7);
    if (next == _travelDayCount) return;
    _travelDayCount = next;
    _notify();
  }

  void setTravelStartDate(DateTime date) {
    final now = DateTime.now();
    final minDate = DateTime(now.year, now.month, now.day);
    final maxDate = minDate.add(const Duration(days: 365));
    var clean = DateTime(date.year, date.month, date.day);
    if (clean.isBefore(minDate)) clean = minDate;
    if (clean.isAfter(maxDate)) clean = maxDate;
    if (_travelStartDate == clean) return;
    _travelStartDate = clean;
    _notify();
  }

  void setTravelPackingMode(String mode) {
    final normalized = normalizePackingMode(mode);
    if (normalized == _travelPackingMode) return;
    _travelPackingMode = normalized;
    _notify();
  }

  void setTravelDayOverride(
    int index, {
    String? occasion,
    String? note,
    List<String>? anchorItemIds,
  }) {
    if (index < 0 || index >= _travelDayOverrides.length) return;
    final current = _travelDayOverrides[index];
    final nextNote = note == null
        ? current.note
        : (note.length > 120 ? note.substring(0, 120) : note);
    _travelDayOverrides[index] = current.copyWith(
      occasion: occasion == null ? current.occasion : normalizeTravelOccasion(occasion),
      note: nextNote,
      anchorItemIds: anchorItemIds == null
          ? null
          : _sanitizeAnchors(anchorItemIds),
    );
    _notify();
  }

  void toggleTravelConcept(String concept) {
    final clean = concept.trim();
    if (clean.isEmpty) return;
    final next = [..._travelConcepts];
    if (!next.remove(clean)) {
      if (next.length >= kMaxPackingConcepts) {
        _noticeMessage =
            'Chọn tối đa $kMaxPackingConcepts phong cách chuyến đi.';
        _notify();
        return;
      }
      next.add(clean);
    }
    _travelConcepts = next;
    _notify();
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
    _travelExhaustedDayIndex = null;
    _notify();
  }

  Future<void> generateTravelPack({DateTime? now}) async {
    final uid = _uid;
    if (uid == null || isBusy) return;
    if (!canMakeOutfit) {
      _errorMessage = PlannerViewModel.missingItemsMessage;
      _notify();
      return;
    }
    final dest = _travelDestination.trim();
    if (dest.length < 2) {
      _errorMessage = 'Vui lòng nhập tên điểm đến (ít nhất 2 ký tự).';
      _notify();
      return;
    }

    final start = now ?? travelStartDate;
    _clearInlineEditState();
    _isGeneratingTravel = true;
    _errorMessage = null;
    _noticeMessage = null;
    _notify();

    try {
      final res = await _service.generateTravelPack(
        context: _context(),
        destination: dest,
        days: [
          for (var i = 0; i < _travelDayCount; i++)
            WeeklyDayRequest(
              date: DateTime(start.year, start.month, start.day + i),
              occasion: normalizeTravelOccasion(_travelDayOverrides[i].occasion),
              note: _travelDayOverrides[i].note.trim().isEmpty
                  ? null
                  : _travelDayOverrides[i].note.trim(),
              anchorItemIds: _sanitizeAnchors(
                _travelDayOverrides[i].anchorItemIds,
              ),
            ),
        ],
        concepts: _travelConcepts,
        userNeeds: _travelUserNeeds.trim().isEmpty
            ? null
            : _travelUserNeeds.trim(),
        packingMode: _travelPackingMode,
      );
      if (_uid != uid) return;
      final generated = res.plan;
      if (generated.days.isEmpty) {
        _errorMessage = 'AI chưa xếp được vali cho chuyến đi này. Hãy thử lại.';
        return;
      }
      _travelUnderstood = res.understood;
      _travelMissingItems = res.missingItems;
      _travelExhaustedDayIndex = null;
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
        _notify();
      }
    }
  }

  Future<void> swapTravelDay(int index, {bool resetSkipped = false}) async {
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
      _notify();
      return;
    }

    _clearInlineEditState();
    _swappingTravelIndex = index;
    _errorMessage = null;
    _noticeMessage = null;
    _notify();

    final baseSkipped = resetSkipped ? const <List<String>>[] : day.skippedOutfits;
    final planForSwap = resetSkipped
        ? current.copyWith(
            days: [
              for (var i = 0; i < current.days.length; i++)
                if (i == index)
                  current.days[i].copyWith(skippedOutfits: const [])
                else
                  current.days[i],
            ],
          )
        : current;

    try {
      final result = await _service.swapTravelDay(
        context: _context(),
        plan: planForSwap,
        dayIndex: index,
      );
      if (_uid != uid) return;
      if (result.understood.isNotEmpty) {
        _travelUnderstood = result.understood;
      }
      if (result.missingItems.isNotEmpty) {
        _travelMissingItems = result.missingItems;
      }
      final next = result.day;
      if (isExhaustedStatus(result.status) || next == null) {
        _travelExhaustedDayIndex = index;
        _noticeMessage =
            result.notice ?? 'Không còn bộ mới phù hợp cho ngày này.';
        return;
      }
      _travelExhaustedDayIndex = null;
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
        _notify();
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
    _notify();

    try {
      await _repository.updatePackingCheckedItems(uid, nextChecked);
    } catch (_) {
      if (_uid == uid && _travelPlan != null) {
        _travelPlan = _travelPlan!.copyWith(checkedItemIds: prevChecked);
        _errorMessage = 'Chưa cập nhật được bảng xếp đồ. Vui lòng thử lại.';
        _notify();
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
    _notify();
    try {
      await _repository.deletePackingPlan(uid);
      if (_uid != uid) return;
      _travelPlan = null;
      _selectedTravelDay = 0;
      _travelUnderstood = const [];
      _travelMissingItems = const [];
      _travelExhaustedDayIndex = null;
      _noticeMessage = 'Đã xóa vali du lịch hiện tại.';
    } catch (_) {
      if (_uid == uid) {
        _errorMessage =
            'Không thể xóa vali du lịch lúc này. Vui lòng thử lại.';
      }
    } finally {
      if (_uid == uid) {
        _isMutating = false;
        _notify();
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
}
