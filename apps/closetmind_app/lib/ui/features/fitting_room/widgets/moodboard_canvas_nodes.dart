part of 'moodboard_canvas.dart';

extension _MoodboardCanvasNodes on _MoodboardCanvasState {
  Widget _buildFrameNode(
    BuildContext context, {
    required FittingRoomViewModel vm,
    required FittingRoom room,
    required RoomOutfitLook look,
    required int index,
    required bool isActive,
    required bool isLeading,
    required bool isDropHovered,
    required Duration animDuration,
  }) {
    final origin = _frameOrigin(look, index);
    final mode = _frameModes[look.id] ?? _FrameViewMode.canvas;
    final preview = look.tryOnPreview;
    final matchesLocal = preview != null && vm.lastResultKey == preview.cacheKey;
    final isDraggingThisFrame = _draggingLookId == look.id;

    final frameContent = _OutfitFrameNode(
      look: look,
      isActive: isActive,
      isLeading: isLeading,
      isDropHovered: isDropHovered,
      isHost: vm.isHost,
      isRoomOpen: room.isOpen,
      canDelete: vm.canDeleteLook(look),
      heartCount: vm.heartCountForLook(look),
      fireCount: vm.fireCountForLook(look),
      myReaction: vm.myReactionForLook(look),
      commentCount: vm.commentsForLook(look.id).length,
      mode: mode,
      fromCache: vm.tryOnFromCache,
      localBeforeBytes: matchesLocal ? vm.lastBeforeBytes : null,
      localResultBytes: matchesLocal ? vm.lastResultBytes : null,
      selectedEntryId:
          _selectedSticker?.lookId == look.id ? _selectedSticker!.entryId : null,
      draggingEntryId:
          _draggingSticker?.lookId == look.id ? _draggingSticker!.entryId : null,
      resizingStickerKey: _resizingStickerKey,
      resizingScale: _resizingScale,
      onSelectFrame: () => vm.selectLook(look.id),
      onModeChanged: (next) => _updateState(() => _frameModes[look.id] = next),
      onHeaderDragStart: room.isOpen
          ? () {
              vm.selectLook(look.id);
              _updateState(() {
                _draggingLookId = look.id;
                _localFrameOffset = Offset(origin.x, origin.y);
              });
            }
          : null,
      onHeaderDragUpdate: room.isOpen
          ? (delta) {
              if (_draggingLookId != look.id || _localFrameOffset == null) {
                return;
              }
              final scaled = delta / _currentScale;
              _updateState(() {
                _localFrameOffset = Offset(
                  (_localFrameOffset!.dx + scaled.dx).clamp(24.0, 1660.0),
                  (_localFrameOffset!.dy + scaled.dy).clamp(40.0, 920.0),
                );
              });
            }
          : null,
      onHeaderDragEnd: room.isOpen
          ? () {
              final finalPos = _localFrameOffset;
              _updateState(() {
                _draggingLookId = null;
                _localFrameOffset = null;
              });
              if (finalPos != null) {
                vm.moveLookFrame(look.id, finalPos.dx, finalPos.dy);
              }
            }
          : null,
      onSelectSticker: (entryId) {
        vm.selectLook(look.id);
        _updateState(() {
          _selectedSticker = _SelectedStickerRef(
            entryId: entryId,
            lookId: look.id,
          );
        });
      },
      onStickerDragStart: (item) {
        final slot = RoomGarmentSnapshot.defaultFrameSlotFor(
          item.category,
          existing: look.items,
        );
        final normX = item.posX ?? slot.posX;
        final normY = item.posY ?? slot.posY;
        final center = Offset(
          origin.x + normX * kOutfitFrameWidth,
          origin.y + kOutfitFrameHeaderHeight + normY * kOutfitFrameBodyHeight,
        );
        _updateState(() {
          _selectedSticker = _SelectedStickerRef(
            entryId: item.entryId,
            lookId: look.id,
          );
          _draggingSticker = _SelectedStickerRef(
            entryId: item.entryId,
            lookId: look.id,
          );
          _localStickerCanvasCenter = center;
          _localStickerScale = item.scale ?? slot.scale;
        });
      },
      onStickerDragUpdate: (delta) {
        if (_localStickerCanvasCenter == null) return;
        final scaled = delta / _currentScale;
        final nextCenter = _localStickerCanvasCenter! + scaled;
        final hit = _hitTestFrameBody(nextCenter);
        _updateState(() {
          _localStickerCanvasCenter = Offset(
            nextCenter.dx.clamp(40.0, kMoodboardCanvasWidth - 40.0),
            nextCenter.dy.clamp(40.0, kMoodboardCanvasHeight - 40.0),
          );
          _hoveredLookId = hit;
        });
      },
      onStickerDragEnd: (item) {
        final dropCenter = _localStickerCanvasCenter;
        _updateState(() {
          _draggingSticker = null;
          _localStickerCanvasCenter = null;
          _localStickerScale = null;
          _hoveredLookId = null;
        });
        if (dropCenter == null) return;
        final targetLookId = _hitTestFrameBody(dropCenter);
        if (targetLookId != null) {
          final targetIdx = vm.looks.indexWhere((e) => e.id == targetLookId);
          final targetOrigin = _frameOrigin(vm.looks[targetIdx], targetIdx);
          final normX = ((dropCenter.dx - targetOrigin.x) / kOutfitFrameWidth)
              .clamp(0.08, 0.92);
          final normY =
              ((dropCenter.dy - (targetOrigin.y + kOutfitFrameHeaderHeight)) /
                      kOutfitFrameBodyHeight)
                  .clamp(0.08, 0.92);
          vm.moveStickerAcrossContainers(
            entryId: item.entryId,
            fromLookId: look.id,
            toLookId: targetLookId,
            destX: normX,
            destY: normY,
          );
        } else {
          vm.moveStickerAcrossContainers(
            entryId: item.entryId,
            fromLookId: look.id,
            toLookId: null,
            destX: dropCenter.dx,
            destY: dropCenter.dy,
          );
        }
      },
      onResizeStart: (item) {
        _updateState(() {
          _resizingStickerKey = '${look.id}_${item.entryId}';
          _resizingScale = item.scale ?? 1.0;
        });
      },
      onResizeUpdate: (delta) {
        if (_resizingScale == null) return;
        final scaled = (delta.dx + delta.dy) / (180.0 * _currentScale);
        _updateState(() {
          _resizingScale = (_resizingScale! + scaled).clamp(0.45, 1.85);
        });
      },
      onResizeEnd: (item) {
        final finalScale = _resizingScale;
        _updateState(() {
          _resizingStickerKey = null;
          _resizingScale = null;
        });
        if (finalScale != null) {
          final slot = RoomGarmentSnapshot.defaultFrameSlotFor(
            item.category,
            existing: look.items,
          );
          vm.updateStickerTransform(
            lookId: look.id,
            entryId: item.entryId,
            posX: item.posX ?? slot.posX,
            posY: item.posY ?? slot.posY,
            scale: finalScale,
          );
        }
      },
      onBringToFront: (entryId) =>
          vm.bringStickerToFront(lookId: look.id, entryId: entryId),
      onMoveToScratchpad: (item) {
        vm.moveStickerAcrossContainers(
          entryId: item.entryId,
          fromLookId: look.id,
          toLookId: null,
          destX: origin.x + kOutfitFrameWidth + 90,
          destY: origin.y + 180,
        );
        _updateState(() => _selectedSticker = null);
      },
      onRemoveItem: (entryId) {
        vm.removeBoardItem(entryId, lookId: look.id);
        _updateState(() => _selectedSticker = null);
      },
      onVote: (reaction) => vm.toggleReaction(reaction, lookId: look.id),
      onOpenComments: () => widget.onOpenComments(look),
      onOpenTryOn: () => widget.onOpenTryOn(look),
      onClearTryOn: vm.isHost
          ? () => vm.clearSharedTryOnPreview(lookId: look.id)
          : null,
      onDeleteLook:
          vm.canDeleteLook(look) ? () => vm.deleteLook(look.id) : null,
    );

    if (isDraggingThisFrame) {
      return Positioned(
        key: Key('frame_${look.id}'),
        left: origin.x,
        top: origin.y,
        width: kOutfitFrameWidth,
        child: frameContent,
      );
    }

    return AnimatedPositioned(
      key: Key('frame_${look.id}'),
      duration: animDuration,
      curve: Curves.easeOutCubic,
      left: origin.x,
      top: origin.y,
      width: kOutfitFrameWidth,
      child: frameContent,
    );
  }

  Widget _buildScratchpadSticker(
    BuildContext context, {
    required FittingRoomViewModel vm,
    required FittingRoom room,
    required RoomGarmentSnapshot item,
    required int index,
    required List<RoomOutfitLook> looks,
    required Duration animDuration,
  }) {
    final isDraggingThis =
        _draggingSticker?.lookId == null &&
        _draggingSticker?.entryId == item.entryId;
    if (isDraggingThis) return const SizedBox.shrink();

    final keyId = 'scratch_${item.entryId}';
    final isSelected =
        _selectedSticker?.lookId == null &&
        _selectedSticker?.entryId == item.entryId;
    final scale = _resizingStickerKey == keyId && _resizingScale != null
        ? _resizingScale!
        : (item.scale ?? 1.0);
    final size = 114.0 * scale;
    final cx = item.posX ?? (480.0 + (index % 3) * 130.0);
    final cy = item.posY ?? (180.0 + (index ~/ 3) * 140.0);

    final stickerChild = _StickerNode(
      garment: item,
      size: size,
      selected: isSelected,
      badgeLabel: isSelected ? 'Nháp' : null,
      canEdit: room.isOpen,
      onTap: () => _updateState(() {
        _selectedSticker = _SelectedStickerRef(entryId: item.entryId);
      }),
      onDragStart: () {
        _updateState(() {
          _selectedSticker = _SelectedStickerRef(entryId: item.entryId);
          _draggingSticker = _SelectedStickerRef(entryId: item.entryId);
          _localStickerCanvasCenter = Offset(cx, cy);
          _localStickerScale = scale;
        });
      },
      onDragUpdate: (delta) {
        if (_localStickerCanvasCenter == null) return;
        final scaled = delta / _currentScale;
        final next = _localStickerCanvasCenter! + scaled;
        final hit = _hitTestFrameBody(next);
        _updateState(() {
          _localStickerCanvasCenter = Offset(
            next.dx.clamp(40.0, kMoodboardCanvasWidth - 40.0),
            next.dy.clamp(40.0, kMoodboardCanvasHeight - 40.0),
          );
          _hoveredLookId = hit;
        });
      },
      onDragEnd: () {
        final dropCenter = _localStickerCanvasCenter;
        _updateState(() {
          _draggingSticker = null;
          _localStickerCanvasCenter = null;
          _localStickerScale = null;
          _hoveredLookId = null;
        });
        if (dropCenter == null) return;
        final targetLookId = _hitTestFrameBody(dropCenter);
        if (targetLookId != null) {
          final targetIdx = looks.indexWhere((e) => e.id == targetLookId);
          final targetOrigin = _frameOrigin(looks[targetIdx], targetIdx);
          final normX = ((dropCenter.dx - targetOrigin.x) / kOutfitFrameWidth)
              .clamp(0.08, 0.92);
          final normY =
              ((dropCenter.dy - (targetOrigin.y + kOutfitFrameHeaderHeight)) /
                      kOutfitFrameBodyHeight)
                  .clamp(0.08, 0.92);
          vm.moveStickerAcrossContainers(
            entryId: item.entryId,
            fromLookId: null,
            toLookId: targetLookId,
            destX: normX,
            destY: normY,
          );
        } else {
          vm.updateStickerTransform(
            lookId: null,
            entryId: item.entryId,
            posX: dropCenter.dx,
            posY: dropCenter.dy,
          );
        }
      },
      onResizeStart: () {
        _updateState(() {
          _resizingStickerKey = keyId;
          _resizingScale = scale;
        });
      },
      onResizeUpdate: (delta) {
        if (_resizingScale == null) return;
        final scaled = (delta.dx + delta.dy) / (180.0 * _currentScale);
        _updateState(() {
          _resizingScale = (_resizingScale! + scaled).clamp(0.45, 1.85);
        });
      },
      onResizeEnd: () {
        final finalScale = _resizingScale;
        _updateState(() {
          _resizingStickerKey = null;
          _resizingScale = null;
        });
        if (finalScale != null) {
          vm.updateStickerTransform(
            lookId: null,
            entryId: item.entryId,
            posX: cx,
            posY: cy,
            scale: finalScale,
          );
        }
      },
      onBringToFront: () => vm.bringStickerToFront(entryId: item.entryId),
      onSecondaryMove: vm.activeLook != null
          ? () {
              final target = vm.activeLook!;
              final slot = RoomGarmentSnapshot.defaultFrameSlotFor(
                item.category,
                existing: target.items,
              );
              vm.moveStickerAcrossContainers(
                entryId: item.entryId,
                fromLookId: null,
                toLookId: target.id,
                destX: slot.posX,
                destY: slot.posY,
              );
              _updateState(() => _selectedSticker = null);
            }
          : null,
      secondaryMoveLabel: 'Vào khung',
      onRemove: () {
        vm.removeScratchpadItem(item.entryId);
        _updateState(() => _selectedSticker = null);
      },
    );

    return AnimatedPositioned(
      key: Key('scratchpad_${item.entryId}'),
      duration: animDuration,
      curve: Curves.easeOutCubic,
      left: cx - size / 2,
      top: cy - size / 2 - (isSelected ? 52 : 0),
      child: stickerChild,
    );
  }

  Widget _buildDraggingGhost(
    BuildContext context, {
    required FittingRoomViewModel vm,
    required _SelectedStickerRef ref,
    required Offset center,
  }) {
    RoomGarmentSnapshot? item;
    if (ref.lookId != null) {
      final look = vm.looks.where((e) => e.id == ref.lookId).firstOrNull;
      item = look?.items.where((e) => e.entryId == ref.entryId).firstOrNull;
    } else {
      item = vm.scratchpadItems.where((e) => e.entryId == ref.entryId).firstOrNull;
    }
    if (item == null) return const SizedBox.shrink();

    final size = 112.0 * (_localStickerScale ?? item.scale ?? 1.0);
    return Positioned(
      left: center.dx - size / 2,
      top: center.dy - size / 2,
      child: IgnorePointer(
        child: Opacity(
          opacity: 0.9,
          child: SizedBox(
            width: size,
            height: size,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: GarmentImage(
                item: item.toTempGarmentItem(),
                fit: BoxFit.contain,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
