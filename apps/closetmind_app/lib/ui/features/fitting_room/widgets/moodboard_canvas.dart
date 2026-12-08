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

part 'moodboard_canvas_nodes.dart';
part 'moodboard_frame_controls.dart';
part 'moodboard_outfit_frame.dart';
part 'moodboard_sticker_and_chrome.dart';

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

  void _updateState(VoidCallback fn) => setState(fn);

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
}
