import 'package:flutter/material.dart';

import '../theme/closet_colors.dart';

enum AtelierScene {
  weeklyLoading,
  tryOnLoading,
  loginDoor,
  fittingRoomEntrance,
}

extension AtelierSceneAsset on AtelierScene {
  String get assetPath => switch (this) {
    AtelierScene.weeklyLoading => 'assets/atelier/loading_weekly_stylist.png',
    AtelierScene.tryOnLoading => 'assets/atelier/loading_tryon_mirror.png',
    AtelierScene.loginDoor => 'assets/atelier/login_atelier_door.png',
    AtelierScene.fittingRoomEntrance =>
      'assets/atelier/fitting_room_curtain.png',
  };
}

/// Reusable storytelling illustration slot for Cozy Boutique Atelier.
///
/// Renders the cohesive Atelier illustration PNG when available and falls back
/// seamlessly to a 60fps `CustomPainter` vignette. Respects Reduce Motion.
class AtelierIllustrationSlot extends StatefulWidget {
  const AtelierIllustrationSlot({
    super.key,
    required this.scene,
    this.size,
    this.compact = false,
    this.animate = true,
  });

  final AtelierScene scene;
  final double? size;
  final bool compact;
  final bool animate;

  @override
  State<AtelierIllustrationSlot> createState() =>
      _AtelierIllustrationSlotState();
}

class _AtelierIllustrationSlotState extends State<AtelierIllustrationSlot>
    with SingleTickerProviderStateMixin {
  AnimationController? _controller;
  bool _reduceMotion = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncAnimation();
  }

  @override
  void didUpdateWidget(covariant AtelierIllustrationSlot oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.animate != widget.animate) {
      _syncAnimation();
    }
  }

  void _syncAnimation() {
    _reduceMotion = MediaQuery.disableAnimationsOf(context);
    final shouldAnimate = widget.animate && !_reduceMotion;
    if (shouldAnimate) {
      _controller ??= AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 2400),
      );
      if (!_controller!.isAnimating) {
        _controller!.repeat(reverse: true);
      }
    } else {
      _controller?.stop();
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    final dimension = widget.size ?? (widget.compact ? 128.0 : 188.0);
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final decodePx = (dimension * dpr).round().clamp(160, 720);

    final illustration = SizedBox(
      width: dimension,
      height: dimension,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: Image.asset(
          widget.scene.assetPath,
          fit: BoxFit.contain,
          cacheWidth: decodePx,
          filterQuality: FilterQuality.medium,
          errorBuilder: (_, _, _) => CustomPaint(
            size: Size.square(dimension),
            painter: _AtelierFallbackPainter(
              scene: widget.scene,
              colors: colors,
            ),
          ),
        ),
      ),
    );

    final controller = _controller;
    if (!widget.animate || _reduceMotion || controller == null) {
      return ExcludeSemantics(child: illustration);
    }

    return ExcludeSemantics(
      child: AnimatedBuilder(
        animation: controller,
        builder: (context, child) {
          final dy =
              Tween<double>(begin: -4.0, end: 4.0)
                  .chain(CurveTween(curve: Curves.easeInOutSine))
                  .evaluate(controller);
          return Transform.translate(
            offset: Offset(0, dy),
            child: child,
          );
        },
        child: illustration,
      ),
    );
  }
}

class _AtelierFallbackPainter extends CustomPainter {
  const _AtelierFallbackPainter({required this.scene, required this.colors});

  final AtelierScene scene;
  final ClosetColors colors;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 180.0;
    final bgPaint = Paint()..color = colors.runway;
    canvas.drawRRect(
      RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(20 * s)),
      bgPaint,
    );

    final ink = Paint()
      ..color = colors.cabinetInk
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6 * s
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final oakFill = Paint()..color = colors.honeyOak.withValues(alpha: 0.45);
    final creamFill = Paint()..color = colors.oakInterior;
    final brassFill = Paint()..color = colors.brushedBrass;
    final terracottaFill = Paint()..color = colors.terracotta.withValues(alpha: 0.8);

    switch (scene) {
      case AtelierScene.weeklyLoading:
        // Wooden rack frame + brass rod + 3 hanging garments + sun accent
        canvas.drawLine(
          Offset(26 * s, 146 * s),
          Offset(154 * s, 146 * s),
          ink,
        );
        canvas.drawLine(
          Offset(42 * s, 44 * s),
          Offset(42 * s, 146 * s),
          ink,
        );
        canvas.drawLine(
          Offset(138 * s, 44 * s),
          Offset(138 * s, 146 * s),
          ink,
        );
        final rod = RRect.fromRectAndRadius(
          Rect.fromLTWH(34 * s, 42 * s, 112 * s, 6 * s),
          Radius.circular(3 * s),
        );
        canvas.drawRRect(rod, brassFill);
        canvas.drawRRect(rod, ink);

        // 3 hanging garments
        final itemRects = [
          (Rect.fromLTWH(52 * s, 60 * s, 24 * s, 54 * s), creamFill),
          (Rect.fromLTWH(78 * s, 62 * s, 26 * s, 62 * s), terracottaFill),
          (Rect.fromLTWH(106 * s, 60 * s, 22 * s, 48 * s), oakFill),
        ];
        for (final (rect, fill) in itemRects) {
          final cx = rect.center.dx;
          canvas.drawLine(Offset(cx, 48 * s), Offset(cx, rect.top), ink);
          final rrect = RRect.fromRectAndRadius(rect, Radius.circular(6 * s));
          canvas.drawRRect(rrect, fill);
          canvas.drawRRect(rrect, ink);
        }
        // Small sun accent
        canvas.drawCircle(Offset(146 * s, 28 * s), 9 * s, oakFill);
        canvas.drawCircle(Offset(146 * s, 28 * s), 9 * s, ink);

      case AtelierScene.tryOnLoading:
        // Arched wooden standing mirror + linen curtain drape
        final arch = RRect.fromRectAndCorners(
          Rect.fromLTWH(52 * s, 24 * s, 76 * s, 126 * s),
          topLeft: Radius.circular(38 * s),
          topRight: Radius.circular(38 * s),
          bottomLeft: Radius.circular(8 * s),
          bottomRight: Radius.circular(8 * s),
        );
        canvas.drawRRect(arch, creamFill);
        canvas.drawRRect(arch, ink);
        canvas.drawLine(
          Offset(34 * s, 150 * s),
          Offset(146 * s, 150 * s),
          ink,
        );

      case AtelierScene.loginDoor:
      case AtelierScene.fittingRoomEntrance:
        final frame = RRect.fromRectAndCorners(
          Rect.fromLTWH(40 * s, 24 * s, 100 * s, 128 * s),
          topLeft: Radius.circular(50 * s),
          topRight: Radius.circular(50 * s),
          bottomLeft: Radius.circular(4 * s),
          bottomRight: Radius.circular(4 * s),
        );
        canvas.drawRRect(frame, oakFill);
        canvas.drawRRect(frame, ink);
        canvas.drawLine(
          Offset(90 * s, 24 * s),
          Offset(90 * s, 152 * s),
          ink,
        );
    }
  }

  @override
  bool shouldRepaint(_AtelierFallbackPainter oldDelegate) =>
      oldDelegate.scene != scene || oldDelegate.colors != colors;
}
