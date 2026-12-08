import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../../../domain/models/fitting_room_models.dart';
import '../../../core/theme/atelier_motion.dart';
import '../../../core/theme/closet_colors.dart';
import '../../../core/theme/closet_typography.dart';
import '../../../core/widgets/tactile_button.dart';
import '../../closet/widgets/garment_card.dart';
import '../../try_on/widgets/before_after_slider.dart';
import '../view_models/fitting_room_view_model.dart';
import 'room_garment_dock.dart';

const double kMoodboardCanvasWidth = 2000.0;
const double kMoodboardCanvasHeight = 1400.0;
const double kOutfitFrameWidth = 300.0;
const double kOutfitFrameHeaderHeight = 48.0;
const double kOutfitFrameBodyHeight = 336.0;
const double kOutfitFrameFooterHeight = 58.0;
const double kOutfitFrameTotalHeight =
    kOutfitFrameHeaderHeight + kOutfitFrameBodyHeight + kOutfitFrameFooterHeight;

enum _FrameViewMode { canvas, aiPreview }

class _SelectedStickerRef {
  const _SelectedStickerRef({required this.entryId, this.lookId});
  final String entryId;
  final String? lookId;
}

class MoodboardCanvas extends StatefulWidget {
  const MoodboardCanvas({
    super.key,
    required this.vm,
    required this.isDockOpen,
    required this.onToggleDock,
    required this.onOpenInvite,
    required this.onOpenComments,
    required this.onOpenTryOn,
  });

  final FittingRoomViewModel vm;
  final bool isDockOpen;
  final VoidCallback onToggleDock;
  final VoidCallback onOpenInvite;
  final ValueChanged<RoomOutfitLook> onOpenComments;
  final ValueChanged<RoomOutfitLook> onOpenTryOn;

  @override
  State<MoodboardCanvas> createState() => _MoodboardCanvasState();
}

class _MoodboardCanvasState extends State<MoodboardCanvas> {
  final GlobalKey _viewportKey = GlobalKey();
  late final TransformationController _transformController;

  // Keeps initial camera at scale 1.0 centered on look_1 (120, 110) so all tap
  // targets inside the default frame maintain exact 1:1 48dp+ screen dimensions.
  static const double _initialOffsetX = -64.0;
  static const double _initialOffsetY = -72.0;

  final Map<String, _FrameViewMode> _frameModes = {};
  _SelectedStickerRef? _selectedSticker;
  String? _hoveredLookId;

  // Local 60fps drag state (isolated from InteractiveViewer pan/zoom).
  String? _draggingLookId;
  Offset? _localFrameOffset;

  _SelectedStickerRef? _draggingSticker;
  Offset? _localStickerCanvasCenter;
  double? _localStickerScale;

  String? _resizingStickerKey;
  double? _resizingScale;

  bool get _isActivelyDragging =>
      _draggingLookId != null ||
      _draggingSticker != null ||
      _resizingStickerKey != null;

  @override
  void initState() {
    super.initState();
    _transformController = TransformationController(
      Matrix4.translationValues(_initialOffsetX, _initialOffsetY, 0),
    );
  }

  @override
  void dispose() {
    _transformController.dispose();
    super.dispose();
  }

  double get _currentScale =>
      _transformController.value.getMaxScaleOnAxis().clamp(0.32, 2.0);

  ({double x, double y}) _frameOrigin(RoomOutfitLook look, int index) {
    if (_draggingLookId == look.id && _localFrameOffset != null) {
      return (x: _localFrameOffset!.dx, y: _localFrameOffset!.dy);
    }
    final fallback = RoomOutfitLook.defaultFramePosition(index);
    return (
      x: look.frameX ?? fallback.x,
      y: look.frameY ?? fallback.y,
    );
  }

  String? _hitTestFrameBody(Offset scenePos) {
    final looks = widget.vm.looks;
    for (var i = looks.length - 1; i >= 0; i--) {
      final look = looks[i];
      final origin = _frameOrigin(look, i);
      final bodyRect = Rect.fromLTWH(
        origin.x,
        origin.y + kOutfitFrameHeaderHeight,
        kOutfitFrameWidth,
        kOutfitFrameBodyHeight,
      );
      if (bodyRect.contains(scenePos)) {
        return look.id;
      }
    }
    return null;
  }

  Offset _globalToScene(Offset globalOffset) {
    final box = _viewportKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null) return const Offset(270, 270);
    final local = box.globalToLocal(globalOffset);
    return _transformController.toScene(local);
  }

  void _fitAllFrames() {
    final box = _viewportKey.currentContext?.findRenderObject() as RenderBox?;
    final looks = widget.vm.looks;
    if (box == null || looks.isEmpty) return;

    var minX = double.infinity;
    var minY = double.infinity;
    var maxX = -double.infinity;
    var maxY = -double.infinity;

    for (var i = 0; i < looks.length; i++) {
      final origin = _frameOrigin(looks[i], i);
      minX = math.min(minX, origin.x);
      minY = math.min(minY, origin.y);
      maxX = math.max(maxX, origin.x + kOutfitFrameWidth);
      maxY = math.max(maxY, origin.y + kOutfitFrameTotalHeight);
    }

    final viewSize = box.size;
    final usableHeight = math.max(200.0, viewSize.height - 88.0);
    final contentWidth = (maxX - minX) + 64.0;
    final contentHeight = (maxY - minY) + 48.0;
    final scaleX = viewSize.width / contentWidth;
    final scaleY = usableHeight / contentHeight;
    final targetScale = math.min(scaleX, scaleY).clamp(0.32, 1.0);

    final scaledW = (maxX - minX) * targetScale;
    final scaledH = (maxY - minY) * targetScale;
    final centerX = (minX + maxX) / 2;
    final centerY = (minY + maxY) / 2;
    final tx = scaledW <= viewSize.width - 32.0
        ? viewSize.width / 2 - centerX * targetScale
        : 16.0 - minX * targetScale;
    final ty = scaledH <= usableHeight - 24.0
        ? usableHeight / 2 - centerY * targetScale
        : 16.0 - minY * targetScale;

    setState(() {
      _transformController.value = Matrix4.identity()
        ..translateByDouble(tx, ty, 0, 1)
        ..scaleByDouble(targetScale, targetScale, 1, 1);
    });
  }

  @override
  Widget build(BuildContext context) {
    final vm = widget.vm;
    final room = vm.activeRoom;
    if (room == null) return const SizedBox.shrink();

    final colors = context.closetColors;
    final looks = vm.looks;
    final scratchpad = vm.scratchpadItems;
    final activeLook = vm.activeLook;
    final leadingId = vm.leadingLookId;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final animDuration =
        disableAnimations ? Duration.zero : const Duration(milliseconds: 220);
    final bottomPadding = MediaQuery.paddingOf(context).bottom;

    return Stack(
      children: [
        // 1. 2D Pan/Zoom Dot-Grid Canvas + Dock Drop Target
        Positioned.fill(
          child: DragTarget<DockDragPayload>(
            onMove: (details) {
              final scene = _globalToScene(details.offset + const Offset(48, 48));
              final hit = _hitTestFrameBody(scene);
              if (hit != _hoveredLookId) {
                setState(() => _hoveredLookId = hit);
              }
            },
            onLeave: (_) {
              if (_hoveredLookId != null) {
                setState(() => _hoveredLookId = null);
              }
            },
            onAcceptWithDetails: (details) {
              setState(() => _hoveredLookId = null);
              final scene = _globalToScene(details.offset + const Offset(48, 48));
              final hitLookId = _hitTestFrameBody(scene);
              double dropX = scene.dx;
              double dropY = scene.dy;
              if (hitLookId != null) {
                final idx = looks.indexWhere((e) => e.id == hitLookId);
                final origin = _frameOrigin(looks[idx], idx);
                dropX = ((scene.dx - origin.x) / kOutfitFrameWidth).clamp(0.10, 0.90);
                dropY = ((scene.dy - (origin.y + kOutfitFrameHeaderHeight)) /
                        kOutfitFrameBodyHeight)
                    .clamp(0.10, 0.90);
              }
              final payload = details.data;
              if (payload.ownItem != null) {
                vm.dropOwnGarmentOnCanvas(
                  payload.ownItem!,
                  targetLookId: hitLookId,
                  x: dropX,
                  y: dropY,
                );
              } else if (payload.rackItem != null) {
                vm.dropRackItemOnCanvas(
                  payload.rackItem!,
                  targetLookId: hitLookId,
                  x: dropX,
                  y: dropY,
                );
              }
            },
            builder: (context, _, _) {
              return Container(
                key: _viewportKey,
                color: colors.runway,
                child: InteractiveViewer(
                  transformationController: _transformController,
                  constrained: false,
                  boundaryMargin: const EdgeInsets.all(240),
                  minScale: 0.32,
                  maxScale: 2.0,
                  panEnabled: !_isActivelyDragging,
                  scaleEnabled: !_isActivelyDragging,
                  child: SizedBox(
                    width: kMoodboardCanvasWidth,
                    height: kMoodboardCanvasHeight,
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Positioned.fill(
                          child: ExcludeSemantics(
                            child: GestureDetector(
                              excludeFromSemantics: true,
                    behavior: HitTestBehavior.translucent,
                              onTap: () {
                                if (_selectedSticker != null) {
                                  setState(() => _selectedSticker = null);
                                }
                              },
                              child: CustomPaint(
                                painter: _DotGridPainter(
                                  dotColor: colors.hairlineSand,
                                ),
                              ),
                            ),
                          ),
                        ),
                          // Render Outfit Frames
                          for (var i = 0; i < looks.length; i++)
                            _buildFrameNode(
                              context,
                              vm: vm,
                              room: room,
                              look: looks[i],
                              index: i,
                              isActive: activeLook?.id == looks[i].id,
                              isLeading: leadingId == looks[i].id,
                              isDropHovered: _hoveredLookId == looks[i].id,
                              animDuration: animDuration,
                            ),
                          // Render Scratchpad Stickers (outside Frames)
                          for (var i = 0; i < scratchpad.length; i++)
                            _buildScratchpadSticker(
                              context,
                              vm: vm,
                              room: room,
                              item: scratchpad[i],
                              index: i,
                              looks: looks,
                              animDuration: animDuration,
                            ),
                          // Floating dragged sticker preview when dragging across containers
                          if (_draggingSticker != null &&
                              _localStickerCanvasCenter != null)
                            _buildDraggingGhost(
                              context,
                              vm: vm,
                              ref: _draggingSticker!,
                              center: _localStickerCanvasCenter!,
                            ),
                        ],
                      ),
                    ),
                  ),
                );
              },
          ),
        ),

        // 2. Floating Bottom Figma Toolbar (hidden when dock is open)
        if (!widget.isDockOpen)
          Positioned(
            left: 16,
            right: 16,
            bottom: 14 + bottomPadding,
            child: Center(
              child: _FigmaFloatingToolbar(
                canCreateLook: vm.canCreateLook,
                isRoomOpen: room.isOpen,
                onCreateLook: vm.createLook,
                onToggleDock: widget.onToggleDock,
                onFitCanvas: _fitAllFrames,
                onOpenInvite: widget.onOpenInvite,
              ),
            ),
          ),
      ],
    );
  }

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
      onModeChanged: (next) => setState(() => _frameModes[look.id] = next),
      onHeaderDragStart: room.isOpen
          ? () {
              vm.selectLook(look.id);
              setState(() {
                _draggingLookId = look.id;
                _localFrameOffset = Offset(origin.x, origin.y);
              });
            }
          : null,
      onHeaderDragUpdate: room.isOpen
          ? (delta) {
              if (_draggingLookId != look.id || _localFrameOffset == null) return;
              final scaled = delta / _currentScale;
              setState(() {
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
              setState(() {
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
        setState(() {
          _selectedSticker = _SelectedStickerRef(entryId: entryId, lookId: look.id);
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
        setState(() {
          _selectedSticker = _SelectedStickerRef(entryId: item.entryId, lookId: look.id);
          _draggingSticker = _SelectedStickerRef(entryId: item.entryId, lookId: look.id);
          _localStickerCanvasCenter = center;
          _localStickerScale = item.scale ?? slot.scale;
        });
      },
      onStickerDragUpdate: (delta) {
        if (_localStickerCanvasCenter == null) return;
        final scaled = delta / _currentScale;
        final nextCenter = _localStickerCanvasCenter! + scaled;
        final hit = _hitTestFrameBody(nextCenter);
        setState(() {
          _localStickerCanvasCenter = Offset(
            nextCenter.dx.clamp(40.0, kMoodboardCanvasWidth - 40.0),
            nextCenter.dy.clamp(40.0, kMoodboardCanvasHeight - 40.0),
          );
          _hoveredLookId = hit;
        });
      },
      onStickerDragEnd: (item) {
        final dropCenter = _localStickerCanvasCenter;
        setState(() {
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
        setState(() {
          _resizingStickerKey = '${look.id}_${item.entryId}';
          _resizingScale = item.scale ?? 1.0;
        });
      },
      onResizeUpdate: (delta) {
        if (_resizingScale == null) return;
        final scaled = (delta.dx + delta.dy) / (180.0 * _currentScale);
        setState(() {
          _resizingScale = (_resizingScale! + scaled).clamp(0.45, 1.85);
        });
      },
      onResizeEnd: (item) {
        final finalScale = _resizingScale;
        setState(() {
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
        setState(() => _selectedSticker = null);
      },
      onRemoveItem: (entryId) {
        vm.removeBoardItem(entryId, lookId: look.id);
        setState(() => _selectedSticker = null);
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
      onTap: () => setState(() {
        _selectedSticker = _SelectedStickerRef(entryId: item.entryId);
      }),
      onDragStart: () {
        setState(() {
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
        setState(() {
          _localStickerCanvasCenter = Offset(
            next.dx.clamp(40.0, kMoodboardCanvasWidth - 40.0),
            next.dy.clamp(40.0, kMoodboardCanvasHeight - 40.0),
          );
          _hoveredLookId = hit;
        });
      },
      onDragEnd: () {
        final dropCenter = _localStickerCanvasCenter;
        setState(() {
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
        setState(() {
          _resizingStickerKey = keyId;
          _resizingScale = scale;
        });
      },
      onResizeUpdate: (delta) {
        if (_resizingScale == null) return;
        final scaled = (delta.dx + delta.dy) / (180.0 * _currentScale);
        setState(() {
          _resizingScale = (_resizingScale! + scaled).clamp(0.45, 1.85);
        });
      },
      onResizeEnd: () {
        final finalScale = _resizingScale;
        setState(() {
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
              setState(() => _selectedSticker = null);
            }
          : null,
      secondaryMoveLabel: 'Vào khung',
      onRemove: () {
        vm.removeScratchpadItem(item.entryId);
        setState(() => _selectedSticker = null);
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

class _OutfitFrameNode extends StatefulWidget {
  const _OutfitFrameNode({
    required this.look,
    required this.isActive,
    required this.isLeading,
    required this.isDropHovered,
    required this.isHost,
    required this.isRoomOpen,
    required this.canDelete,
    required this.heartCount,
    required this.fireCount,
    required this.myReaction,
    required this.commentCount,
    required this.mode,
    required this.fromCache,
    this.localBeforeBytes,
    this.localResultBytes,
    this.selectedEntryId,
    this.draggingEntryId,
    this.resizingStickerKey,
    this.resizingScale,
    required this.onSelectFrame,
    required this.onModeChanged,
    this.onHeaderDragStart,
    this.onHeaderDragUpdate,
    this.onHeaderDragEnd,
    required this.onSelectSticker,
    required this.onStickerDragStart,
    required this.onStickerDragUpdate,
    required this.onStickerDragEnd,
    required this.onResizeStart,
    required this.onResizeUpdate,
    required this.onResizeEnd,
    required this.onBringToFront,
    required this.onMoveToScratchpad,
    required this.onRemoveItem,
    required this.onVote,
    required this.onOpenComments,
    required this.onOpenTryOn,
    this.onClearTryOn,
    this.onDeleteLook,
  });

  final RoomOutfitLook look;
  final bool isActive;
  final bool isLeading;
  final bool isDropHovered;
  final bool isHost;
  final bool isRoomOpen;
  final bool canDelete;
  final int heartCount;
  final int fireCount;
  final String? myReaction;
  final int commentCount;
  final _FrameViewMode mode;
  final bool fromCache;
  final Uint8List? localBeforeBytes;
  final Uint8List? localResultBytes;
  final String? selectedEntryId;
  final String? draggingEntryId;
  final String? resizingStickerKey;
  final double? resizingScale;
  final VoidCallback onSelectFrame;
  final ValueChanged<_FrameViewMode> onModeChanged;
  final VoidCallback? onHeaderDragStart;
  final ValueChanged<Offset>? onHeaderDragUpdate;
  final VoidCallback? onHeaderDragEnd;
  final ValueChanged<String> onSelectSticker;
  final ValueChanged<RoomGarmentSnapshot> onStickerDragStart;
  final ValueChanged<Offset> onStickerDragUpdate;
  final ValueChanged<RoomGarmentSnapshot> onStickerDragEnd;
  final ValueChanged<RoomGarmentSnapshot> onResizeStart;
  final ValueChanged<Offset> onResizeUpdate;
  final ValueChanged<RoomGarmentSnapshot> onResizeEnd;
  final ValueChanged<String> onBringToFront;
  final ValueChanged<RoomGarmentSnapshot> onMoveToScratchpad;
  final ValueChanged<String> onRemoveItem;
  final ValueChanged<String> onVote;
  final VoidCallback onOpenComments;
  final VoidCallback onOpenTryOn;
  final VoidCallback? onClearTryOn;
  final VoidCallback? onDeleteLook;

  @override
  State<_OutfitFrameNode> createState() => _OutfitFrameNodeState();
}

class _OutfitFrameNodeState extends State<_OutfitFrameNode> {
  String? _burstEmoji;
  int _burstSeq = 0;

  void _handleVoteTap(String reaction) {
    if (widget.myReaction != reaction) {
      AtelierHaptics.light();
      setState(() {
        _burstEmoji = reaction == 'heart' ? '❤️' : '🔥';
        _burstSeq++;
      });
    } else {
      AtelierHaptics.selection();
    }
    widget.onVote(reaction);
  }

  @override
  Widget build(BuildContext context) {
    final look = widget.look;
    final isActive = widget.isActive;
    final isLeading = widget.isLeading;
    final isDropHovered = widget.isDropHovered;
    final isHost = widget.isHost;
    final isRoomOpen = widget.isRoomOpen;
    final canDelete = widget.canDelete;
    final heartCount = widget.heartCount;
    final fireCount = widget.fireCount;
    final myReaction = widget.myReaction;
    final commentCount = widget.commentCount;
    final mode = widget.mode;
    final onSelectFrame = widget.onSelectFrame;
    final onModeChanged = widget.onModeChanged;
    final onHeaderDragStart = widget.onHeaderDragStart;
    final onHeaderDragUpdate = widget.onHeaderDragUpdate;
    final onHeaderDragEnd = widget.onHeaderDragEnd;
    final onOpenComments = widget.onOpenComments;
    final onOpenTryOn = widget.onOpenTryOn;
    final onDeleteLook = widget.onDeleteLook;

    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);

    final sortedItems = [...look.items]
      ..sort((a, b) => (a.zIndex ?? 0).compareTo(b.zIndex ?? 0));

    final borderColor = isDropHovered
        ? colors.terracotta
        : (isLeading || isActive ? colors.terracotta : colors.hairlineSand);

    return Stack(
      clipBehavior: Clip.none,
      children: [
        Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 1. Figma Frame Top Header (draggable)
        GestureDetector(
          excludeFromSemantics: true,
          behavior: HitTestBehavior.opaque,
          onTap: onSelectFrame,
          onPanStart: onHeaderDragStart != null ? (_) => onHeaderDragStart() : null,
          onPanUpdate:
              onHeaderDragUpdate != null ? (d) => onHeaderDragUpdate(d.delta) : null,
          onPanEnd: onHeaderDragEnd != null ? (_) => onHeaderDragEnd() : null,
          child: SizedBox(
            height: kOutfitFrameHeaderHeight,
            child: Row(
              children: [
                ExcludeSemantics(
                  child: Icon(
                    Icons.drag_indicator_rounded,
                    size: 16,
                    color: isActive ? colors.deepTerracottaInk : colors.warmUmber,
                  ),
                ),
                const SizedBox(width: 4),
                Flexible(
                  child: Text(
                    look.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.labelLarge?.copyWith(
                      color: isActive ? colors.charcoalInk : colors.warmUmber,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (isLeading) ...[
                  const SizedBox(width: 6),
                  Container(
                    key: Key('leading_badge_${look.id}'),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: colors.terracottaWash,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      'Dẫn đầu',
                      style: textTheme.labelSmall?.copyWith(
                        color: colors.deepTerracottaInk,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
                const Spacer(),
                _FrameModeToggle(
                  lookId: look.id,
                  isActive: isActive,
                  mode: mode,
                  hasAiPreview: look.tryOnPreview != null,
                  onChanged: onModeChanged,
                ),
                if (canDelete && onDeleteLook != null)
                  IconButton(
                    key: Key('delete_look_${look.id}'),
                    tooltip: 'Xóa ${look.title}',
                    constraints: const BoxConstraints(
                      minWidth: 48,
                      minHeight: 48,
                    ),
                    padding: EdgeInsets.zero,
                    onPressed: onDeleteLook,
                    icon: Icon(
                      Icons.close_rounded,
                      size: 18,
                      color: colors.warmUmber,
                    ),
                  ),
              ],
            ),
          ),
        ),

        // 2. Artboard Body (Flat-lay Stickers OR AI Preview)
        GestureDetector(
          excludeFromSemantics: true,
          onTap: onSelectFrame,
          child: Container(
            height: kOutfitFrameBodyHeight,
            decoration: BoxDecoration(
              color: colors.canvas,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: borderColor,
                width: isDropHovered || isActive ? 2 : 1,
              ),
              boxShadow: [
                BoxShadow(
                  color: colors.charcoalInk.withValues(alpha: 0.06),
                  blurRadius: 14,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            clipBehavior: Clip.none,
            child: mode == _FrameViewMode.canvas
                ? _buildCanvasBody(context, sortedItems)
                : _buildAiBody(context),
          ),
        ),

        // 3. Bottom Action Pill Bar
        const SizedBox(height: 6),
        SizedBox(
          height: kOutfitFrameFooterHeight - 6,
          child: Row(
            children: [
              _FramePillButton(
                key: Key('vote_heart_${look.id}'),
                label: '❤️ $heartCount',
                semanticLabel: 'Thích ${look.title} ($heartCount)',
                selected: myReaction == 'heart',
                onTap: isRoomOpen ? () => _handleVoteTap('heart') : null,
              ),
              const SizedBox(width: 4),
              _FramePillButton(
                key: Key('vote_fire_${look.id}'),
                label: '🔥 $fireCount',
                semanticLabel: 'Chất ${look.title} ($fireCount)',
                selected: myReaction == 'fire',
                onTap: isRoomOpen ? () => _handleVoteTap('fire') : null,
              ),
              const SizedBox(width: 4),
              _FramePillButton(
                key: Key('open_comments_${look.id}'),
                icon: Icons.chat_bubble_outline_rounded,
                label: '$commentCount',
                semanticLabel: 'Góp ý ${look.title} ($commentCount)',
                selected: false,
                onTap: onOpenComments,
              ),
              const SizedBox(width: 4),
              Flexible(
                child: Align(
                  alignment: Alignment.centerRight,
                  child: _FrameTryOnPill(
                    key: Key('open_tryon_${look.id}'),
                    isHost: isHost,
                    lookTitle: look.title,
                    onTap: isRoomOpen ? onOpenTryOn : null,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    ),
        if (!disableAnimations && _burstEmoji != null)
          Positioned.fill(
            child: IgnorePointer(
              child: ExcludeSemantics(
                child: _ReactionBurstLayer(
                  emoji: _burstEmoji!,
                  burstSeq: _burstSeq,
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildCanvasBody(
    BuildContext context,
    List<RoomGarmentSnapshot> sortedItems,
  ) {
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;

    if (sortedItems.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.checkroom_outlined,
                size: 32,
                color: colors.warmUmber.withValues(alpha: 0.65),
              ),
              const SizedBox(height: 8),
              Text(
                'Kéo thả hoặc chạm đồ\nđể phối vào ${widget.look.title}',
                textAlign: TextAlign.center,
                style: textTheme.bodySmall?.copyWith(color: colors.warmUmber),
              ),
              const SizedBox(height: 4),
              Text(
                'Phối bởi ${widget.look.authorName} · 0/${FittingRoom.maxBoardItems} món',
                style: ClosetTypography.tabular(
                  textTheme.labelSmall?.copyWith(color: colors.warmUmber),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned(
          left: 12,
          bottom: 8,
          child: IgnorePointer(
            child: Text(
              '${sortedItems.length}/${FittingRoom.maxBoardItems} món',
              style: ClosetTypography.tabular(
                textTheme.labelSmall?.copyWith(color: colors.warmUmber),
              ),
            ),
          ),
        ),
        for (final item in sortedItems)
          if (widget.draggingEntryId != item.entryId)
            _buildStickerInsideFrame(context, item),
      ],
    );
  }

  Widget _buildStickerInsideFrame(
    BuildContext context,
    RoomGarmentSnapshot item,
  ) {
    final slot = RoomGarmentSnapshot.defaultFrameSlotFor(
      item.category,
      existing: widget.look.items,
    );
    final normX = (item.posX ?? slot.posX).clamp(0.08, 0.92);
    final normY = (item.posY ?? slot.posY).clamp(0.08, 0.92);
    final keyId = '${widget.look.id}_${item.entryId}';
    final scale = widget.resizingStickerKey == keyId && widget.resizingScale != null
        ? widget.resizingScale!
        : (item.scale ?? slot.scale);
    final size = 108.0 * scale;
    final isSelected = widget.selectedEntryId == item.entryId;

    return Positioned(
      left: normX * kOutfitFrameWidth - size / 2,
      top: normY * kOutfitFrameBodyHeight - size / 2 - (isSelected ? 52 : 0),
      child: _StickerNode(
        garment: item,
        size: size,
        selected: isSelected,
        canEdit: widget.isRoomOpen,
        onTap: () => widget.onSelectSticker(item.entryId),
        onDragStart: () => widget.onStickerDragStart(item),
        onDragUpdate: widget.onStickerDragUpdate,
        onDragEnd: () => widget.onStickerDragEnd(item),
        onResizeStart: () => widget.onResizeStart(item),
        onResizeUpdate: widget.onResizeUpdate,
        onResizeEnd: () => widget.onResizeEnd(item),
        onBringToFront: () => widget.onBringToFront(item.entryId),
        onSecondaryMove: () => widget.onMoveToScratchpad(item),
        secondaryMoveLabel: 'Ra nháp',
        onRemove: () => widget.onRemoveItem(item.entryId),
      ),
    );
  }

  Widget _buildAiBody(BuildContext context) {
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;
    final preview = widget.look.tryOnPreview;

    if (preview == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.auto_awesome_outlined,
                size: 32,
                color: colors.warmUmber,
              ),
              const SizedBox(height: 8),
              Text(
                widget.isHost
                    ? 'Chưa có ảnh mặc thử AI cho ${widget.look.title}'
                    : 'Chưa có ảnh mặc thử AI cho ${widget.look.title}.\nChỉ chủ phòng mới chiếu ảnh AI lên khung này — bạn vẫn có thể bấm "Thử riêng" bên dưới.',
                textAlign: TextAlign.center,
                style: textTheme.bodySmall?.copyWith(color: colors.warmUmber),
              ),
              if (widget.isHost && widget.isRoomOpen) ...[
                const SizedBox(height: 12),
                TactileButton(
                  label: 'Mặc thử ngay',
                  icon: const Icon(Icons.auto_awesome_rounded, size: 16),
                  variant: ClosetButtonVariant.aiAccent,
                  onPressed: widget.onOpenTryOn,
                ),
              ],
            ],
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.all(10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Đang mặc thử: ${preview.garmentName}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.labelMedium?.copyWith(
                    color: colors.charcoalInk,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (widget.fromCache)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: colors.softStone,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text('Cache', style: textTheme.labelSmall),
                ),
              if (widget.isHost && widget.onClearTryOn != null)
                IconButton(
                  tooltip: 'Gỡ ảnh thử đồ',
                  constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                  onPressed: widget.onClearTryOn,
                  icon: Icon(
                    Icons.delete_outline_rounded,
                    size: 18,
                    color: colors.warmUmber,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: widget.localBeforeBytes != null && widget.localResultBytes != null
                  ? BeforeAfterSlider(
                      beforeBytes: widget.localBeforeBytes!,
                      afterBytes: widget.localResultBytes!,
                    )
                  : Image.network(
                      preview.resultImageUrl,
                      semanticLabel: 'Ảnh mặc thử AI ${widget.look.title}',
                      fit: BoxFit.contain,
                      errorBuilder: (_, _, _) => Center(
                        child: Text(
                          'Không tải được ảnh mặc thử.',
                          style: textTheme.bodySmall,
                        ),
                      ),
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

class _StickerNode extends StatelessWidget {
  const _StickerNode({
    required this.garment,
    required this.size,
    required this.selected,
    this.badgeLabel,
    required this.canEdit,
    required this.onTap,
    required this.onDragStart,
    required this.onDragUpdate,
    required this.onDragEnd,
    required this.onResizeStart,
    required this.onResizeUpdate,
    required this.onResizeEnd,
    required this.onBringToFront,
    this.onSecondaryMove,
    required this.secondaryMoveLabel,
    required this.onRemove,
  });

  final RoomGarmentSnapshot garment;
  final double size;
  final bool selected;
  final String? badgeLabel;
  final bool canEdit;
  final VoidCallback onTap;
  final VoidCallback onDragStart;
  final ValueChanged<Offset> onDragUpdate;
  final VoidCallback onDragEnd;
  final VoidCallback onResizeStart;
  final ValueChanged<Offset> onResizeUpdate;
  final VoidCallback onResizeEnd;
  final VoidCallback onBringToFront;
  final VoidCallback? onSecondaryMove;
  final String secondaryMoveLabel;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (selected && canEdit) ...[
          Container(
            decoration: BoxDecoration(
              color: colors.espressoBlack,
              borderRadius: BorderRadius.circular(999),
              boxShadow: [
                BoxShadow(
                  color: colors.charcoalInk.withValues(alpha: 0.2),
                  blurRadius: 8,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _MicroBarAction(
                  label: 'Lên',
                  semanticLabel: 'Đưa món đồ lên lớp trên',
                  icon: Icons.flip_to_front_rounded,
                  onTap: onBringToFront,
                ),
                if (onSecondaryMove != null)
                  _MicroBarAction(
                    label: secondaryMoveLabel,
                    semanticLabel: secondaryMoveLabel == 'Ra nháp'
                        ? 'Chuyển món đồ ra vùng nháp'
                        : 'Đưa món đồ vào khung',
                    icon: Icons.drive_file_move_outline,
                    onTap: onSecondaryMove!,
                  ),
                _MicroBarAction(
                  label: 'Gỡ',
                  semanticLabel: 'Gỡ món đồ khỏi bảng',
                  icon: Icons.close_rounded,
                  onTap: onRemove,
                ),
              ],
            ),
          ),
          const SizedBox(height: 4),
        ],
        Stack(
          clipBehavior: Clip.none,
          children: [
            Semantics(
              button: true,
              selected: selected,
              label: garment.name,
              onTap: onTap,
              excludeSemantics: true,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onTap,
                onPanStart: canEdit ? (_) => onDragStart() : null,
                onPanUpdate: canEdit ? (d) => onDragUpdate(d.delta) : null,
                onPanEnd: canEdit ? (_) => onDragEnd() : null,
                child: Container(
                  width: size,
                  height: size,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    border: selected
                        ? Border.all(color: colors.terracotta, width: 1.75)
                        : null,
                    boxShadow: [
                      BoxShadow(
                        color: colors.charcoalInk.withValues(alpha: 0.08),
                        blurRadius: 10,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: GarmentImage(
                      item: garment.toTempGarmentItem(),
                      fit: BoxFit.contain,
                    ),
                  ),
                ),
              ),
            ),
            if (badgeLabel != null)
              Positioned(
                left: 4,
                top: 4,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: colors.espressoBlack.withValues(alpha: 0.8),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    badgeLabel!,
                    style: textTheme.labelSmall?.copyWith(
                      color: colors.canvas,
                      fontSize: 10,
                    ),
                  ),
                ),
              ),
            if (selected && canEdit)
              Positioned(
                right: -14,
                bottom: -14,
                child: Semantics(
                  label: 'Thay đổi kích thước ${garment.name}',
                  hint: 'Kéo để phóng to hoặc thu nhỏ',
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onPanStart: (_) => onResizeStart(),
                    onPanUpdate: (d) => onResizeUpdate(d.delta),
                    onPanEnd: (_) => onResizeEnd(),
                    child: SizedBox(
                      width: 48,
                      height: 48,
                      child: Center(
                        child: Container(
                          width: 16,
                          height: 16,
                          decoration: BoxDecoration(
                            color: colors.canvas,
                            borderRadius: BorderRadius.circular(4),
                            border: Border.all(color: colors.terracotta, width: 2),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _MicroBarAction extends StatelessWidget {
  const _MicroBarAction({
    required this.label,
    this.semanticLabel,
    required this.icon,
    required this.onTap,
  });

  final String label;
  final String? semanticLabel;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    final effectiveLabel = semanticLabel ?? label;
    return Semantics(
      button: true,
      label: effectiveLabel,
      child: Tooltip(
        message: effectiveLabel,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(999),
          child: ExcludeSemantics(
            child: ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(icon, size: 14, color: colors.canvas),
                    const SizedBox(width: 3),
                    Text(
                      label,
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                            color: colors.canvas,
                            fontWeight: FontWeight.w600,
                          ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _FrameModeToggle extends StatelessWidget {
  const _FrameModeToggle({
    required this.lookId,
    required this.isActive,
    required this.mode,
    required this.hasAiPreview,
    required this.onChanged,
  });

  final String lookId;
  final bool isActive;
  final _FrameViewMode mode;
  final bool hasAiPreview;
  final ValueChanged<_FrameViewMode> onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    final nextMode =
        mode == _FrameViewMode.canvas ? _FrameViewMode.aiPreview : _FrameViewMode.canvas;
    final label = mode == _FrameViewMode.canvas
        ? (hasAiPreview ? 'Ảnh AI' : 'AI')
        : 'Bảng vẽ';
    final tooltipMessage = mode == _FrameViewMode.canvas
        ? 'Xem ảnh AI của khung'
        : 'Quay lại bảng vẽ khung';

    return Semantics(
      button: true,
      label: tooltipMessage,
      child: Tooltip(
        message: tooltipMessage,
        child: Material(
          color: mode == _FrameViewMode.aiPreview
              ? colors.espressoBlack
              : colors.softStone,
          shape: StadiumBorder(side: BorderSide(color: colors.hairlineSand)),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            key: Key('stage_tab_ai_$lookId'),
            onTap: () => onChanged(nextMode),
            child: ExcludeSemantics(
              child: ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        mode == _FrameViewMode.canvas
                            ? Icons.auto_awesome_outlined
                            : Icons.grid_view_rounded,
                        size: 13,
                        color: mode == _FrameViewMode.aiPreview
                            ? colors.canvas
                            : colors.charcoalInk,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        label,
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                              color: mode == _FrameViewMode.aiPreview
                                  ? colors.canvas
                                  : colors.charcoalInk,
                              fontWeight: FontWeight.w600,
                            ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _FramePillButton extends StatelessWidget {
  const _FramePillButton({
    super.key,
    this.icon,
    required this.label,
    required this.semanticLabel,
    required this.selected,
    required this.onTap,
  });

  final IconData? icon;
  final String label;
  final String semanticLabel;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    return Semantics(
      button: true,
      enabled: onTap != null,
      selected: selected,
      label: semanticLabel,
      child: AnimatedScale(
        scale: selected ? 1.04 : 1.0,
        duration: disableAnimations
            ? Duration.zero
            : const Duration(milliseconds: 160),
        curve: AtelierMotion.easeOut,
        child: Material(
          color: selected ? colors.terracottaWash : colors.canvas,
          shape: StadiumBorder(
            side: BorderSide(
              color: selected ? colors.terracotta : colors.hairlineSand,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: ExcludeSemantics(
              child: ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 7),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      if (icon != null) ...[
                        Icon(icon, size: 15, color: colors.charcoalInk),
                        const SizedBox(width: 4),
                      ],
                      Text(
                        label,
                        style: ClosetTypography.tabular(
                          textTheme.labelMedium?.copyWith(
                            color: selected
                                ? colors.deepTerracottaInk
                                : colors.charcoalInk,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ReactionBurstLayer extends StatefulWidget {
  const _ReactionBurstLayer({
    required this.emoji,
    required this.burstSeq,
  });

  final String emoji;
  final int burstSeq;

  @override
  State<_ReactionBurstLayer> createState() => _ReactionBurstLayerState();
}

class _ReactionBurstLayerState extends State<_ReactionBurstLayer>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 650),
    )..forward(from: 0.0);
  }

  @override
  void didUpdateWidget(covariant _ReactionBurstLayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.burstSeq != oldWidget.burstSeq) {
      _controller.forward(from: 0.0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        if (_controller.isDismissed || _controller.isCompleted) {
          return const SizedBox.shrink();
        }
        final t = _controller.value;
        return Stack(
          clipBehavior: Clip.none,
          children: [
            _particle(t, startX: 44, dx: -14, delay: 0.0, size: 22),
            _particle(t, startX: 74, dx: 12, delay: 0.10, size: 24),
            _particle(t, startX: 58, dx: 2, delay: 0.18, size: 18),
          ],
        );
      },
    );
  }

  Widget _particle(
    double t, {
    required double startX,
    required double dx,
    required double delay,
    required double size,
  }) {
    final local = ((t - delay) / (1.0 - delay)).clamp(0.0, 1.0);
    if (local <= 0.0 || local >= 1.0) return const SizedBox.shrink();
    final eased = AtelierMotion.easeOut.transform(local);
    final opacity = (local < 0.25 ? local / 0.25 : 1.0 - ((local - 0.25) / 0.75))
        .clamp(0.0, 1.0);
    final scale = 0.65 + 0.45 * math.sin(local * math.pi);
    return Positioned(
      left: startX + dx * eased,
      bottom: 48 + 92 * eased,
      child: Opacity(
        opacity: opacity,
        child: Transform.scale(
          scale: scale,
          child: Text(widget.emoji, style: TextStyle(fontSize: size)),
        ),
      ),
    );
  }
}

class _FrameTryOnPill extends StatelessWidget {
  const _FrameTryOnPill({
    super.key,
    required this.isHost,
    required this.lookTitle,
    required this.onTap,
  });

  final bool isHost;
  final String lookTitle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;
    final label = isHost ? 'Mặc thử' : 'Thử riêng';
    final semanticLabel = isHost
        ? 'Mặc thử $lookTitle'
        : 'Thử riêng $lookTitle (không chiếu lên phòng)';
    final tooltip = isHost
        ? 'Mặc thử $lookTitle và chiếu lên phòng'
        : 'Thử riêng $lookTitle (không chiếu lên phòng chung)';

    return Semantics(
      button: true,
      enabled: onTap != null,
      label: semanticLabel,
      child: Tooltip(
        message: tooltip,
        child: Material(
          color: onTap != null ? colors.terracottaWash : colors.softStone,
          shape: StadiumBorder(
            side: BorderSide(
              color: onTap != null ? colors.terracotta : colors.hairlineSand,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: ExcludeSemantics(
              child: ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 7),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.auto_awesome_rounded,
                        size: 14,
                        color: colors.deepTerracottaInk,
                      ),
                      const SizedBox(width: 3),
                      Flexible(
                        child: Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: textTheme.labelMedium?.copyWith(
                            color: colors.deepTerracottaInk,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _FigmaFloatingToolbar extends StatelessWidget {
  const _FigmaFloatingToolbar({
    required this.canCreateLook,
    required this.isRoomOpen,
    required this.onCreateLook,
    required this.onToggleDock,
    required this.onFitCanvas,
    required this.onOpenInvite,
  });

  final bool canCreateLook;
  final bool isRoomOpen;
  final VoidCallback onCreateLook;
  final VoidCallback onToggleDock;
  final VoidCallback onFitCanvas;
  final VoidCallback onOpenInvite;

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    return Material(
      color: colors.espressoBlack,
      elevation: 10,
      borderRadius: BorderRadius.circular(999),
      clipBehavior: Clip.antiAlias,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _ToolbarItem(
                key: const Key('create_look_button'),
                icon: Icons.add_box_outlined,
                label: 'Khung',
                semanticLabel: 'Tạo khung bộ đồ mới',
                onTap: canCreateLook ? onCreateLook : null,
              ),
              _ToolbarItem(
                key: const Key('toggle_garment_dock_button'),
                icon: Icons.checkroom_rounded,
                label: 'Đồ',
                semanticLabel: 'Mở khay đồ',
                highlighted: true,
                onTap: isRoomOpen ? onToggleDock : null,
              ),
              _ToolbarItem(
                key: const Key('canvas_fit_button'),
                icon: Icons.fit_screen_outlined,
                label: 'Căn vừa',
                semanticLabel: 'Căn vừa toàn bộ khung trên bảng',
                onTap: onFitCanvas,
              ),
              _ToolbarItem(
                key: const Key('open_invite_sheet_button'),
                icon: Icons.qr_code_2_rounded,
                label: 'Mời',
                semanticLabel: 'Mời bạn vào phòng bằng mã hoặc QR',
                onTap: onOpenInvite,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ToolbarItem extends StatelessWidget {
  const _ToolbarItem({
    super.key,
    required this.icon,
    required this.label,
    required this.semanticLabel,
    this.highlighted = false,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final String semanticLabel;
  final bool highlighted;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    final fg = onTap == null
        ? colors.warmUmber
        : (highlighted ? colors.terracottaWash : colors.canvas);
    return Semantics(
      button: true,
      enabled: onTap != null,
      label: semanticLabel,
      child: Tooltip(
        message: semanticLabel,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(999),
          child: ExcludeSemantics(
            child: ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(icon, size: 18, color: fg),
                    const SizedBox(width: 5),
                    Text(
                      label,
                      style: Theme.of(context).textTheme.labelMedium?.copyWith(
                            color: fg,
                            fontWeight: FontWeight.w600,
                          ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DotGridPainter extends CustomPainter {
  const _DotGridPainter({required this.dotColor});

  final Color dotColor;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = dotColor.withValues(alpha: 0.7)
      ..strokeCap = StrokeCap.round;
    const spacing = 24.0;
    for (double x = spacing; x < size.width; x += spacing) {
      for (double y = spacing; y < size.height; y += spacing) {
        canvas.drawCircle(Offset(x, y), 1.2, paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DotGridPainter oldDelegate) =>
      oldDelegate.dotColor != dotColor;
}
