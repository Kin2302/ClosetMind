import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

import '../../../../domain/models/garment_item.dart';
import '../../../../domain/models/wardrobe_catalog.dart';
import '../../../core/theme/closet_colors.dart';
import '../../../core/theme/closet_typography.dart';
import 'atelier_cabinet_catalog.dart';

/// 60fps Atelier wooden cabinet card for the Walk-in `PageView`.
///
/// Renders 7 distinct wooden silhouettes, automatically swings doors / slides
/// drawers partially open as the cabinet enters the center (`centerFactor`),
/// and runs a spring-driven wide open (`isOpening`) when tapped.
class WalkinCabinetCard extends StatefulWidget {
  const WalkinCabinetCard({
    super.key,
    required this.spec,
    required this.items,
    required this.centerFactor,
    required this.isCentered,
    required this.isOpening,
    required this.onTap,
  });

  final AtelierCabinetSpec spec;
  final List<GarmentItem> items;
  final double centerFactor;
  final bool isCentered;
  final bool isOpening;
  final VoidCallback onTap;

  @override
  State<WalkinCabinetCard> createState() => _WalkinCabinetCardState();
}

class _WalkinCabinetCardState extends State<WalkinCabinetCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _openController;

  @override
  void initState() {
    super.initState();
    _openController = AnimationController(
      vsync: this,
      value: widget.isOpening ? 1.0 : 0.0,
      lowerBound: 0.0,
      upperBound: 1.4,
    );
  }

  @override
  void didUpdateWidget(covariant WalkinCabinetCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isOpening == oldWidget.isOpening) return;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    if (disableAnimations) {
      _openController.value = widget.isOpening ? 1.0 : 0.0;
      return;
    }
    if (widget.isOpening) {
      final spring = SpringSimulation(
        const SpringDescription(mass: 1, stiffness: 180, damping: 24),
        _openController.value,
        1.0,
        1.2,
      );
      _openController.animateWith(spring);
    } else {
      _openController.animateTo(
        0.0,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  void dispose() {
    _openController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;
    final previewItems = widget.items.take(5).toList(growable: false);
    final isTall = widget.spec.style == AtelierCabinetStyle.tallCoat ||
        widget.spec.style == AtelierCabinetStyle.archedSlats;

    return RepaintBoundary(
      child: Semantics(
        button: true,
        selected: widget.isCentered,
        label: 'Mở khoang ${widget.spec.label}, ${widget.items.length} món đồ',
        child: Material(
          key: Key('walkin_cabinet_${widget.spec.category}'),
          type: MaterialType.transparency,
          child: InkWell(
            onTap: widget.onTap,
            borderRadius: BorderRadius.circular(18),
            child: ExcludeSemantics(
              child: AnimatedBuilder(
                animation: _openController,
                builder: (context, _) {
                  final openExtra = _openController.value.clamp(0.0, 1.2);
                  // Centered cabinet rests slightly ajar (~14-16dp dark crevice);
                  // tapping swings doors outward toward the viewer (< 80 deg) and zooms in.
                  const double idleDoorAngle = 0.46;
                  const double openDoorExtra = 0.90;
                  final doorAngle = (widget.centerFactor * idleDoorAngle) +
                      (openExtra * openDoorExtra);
                  final drawerPull =
                      (widget.centerFactor * 0.14) + (openExtra * 0.72);
                  final interiorDarkness =
                      (0.88 * (1.0 - (openExtra / 0.85).clamp(0.0, 1.0)))
                          .clamp(0.0, 0.88);
                  final zoomProgress = Curves.easeInCubic.transform(
                    ((openExtra - 0.25) / 0.75).clamp(0.0, 1.0),
                  );
                  final scale =
                      (0.92 + (widget.centerFactor * 0.08)) +
                      (zoomProgress * 0.12);

                  return Transform.scale(
                    scale: scale,
                    alignment: openExtra > 0.01
                        ? const Alignment(0, 0.25)
                        : Alignment.bottomCenter,
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        // Crown pill overlapping top molding
                        _CrownCountPill(
                          label: '${widget.spec.label} · ${widget.items.length}',
                          isCentered: widget.isCentered,
                        ),
                        const SizedBox(height: 6),
                        Expanded(
                          child: Padding(
                            padding: EdgeInsets.only(top: isTall ? 0 : 12),
                            child: _CabinetShell(
                              spec: widget.spec,
                              previewItems: previewItems,
                              doorAngle: doorAngle,
                              drawerPull: drawerPull,
                              interiorDarkness: interiorDarkness,
                              colors: colors,
                              textTheme: textTheme,
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CrownCountPill extends StatelessWidget {
  const _CrownCountPill({
    required this.label,
    required this.isCentered,
  });

  final String label;
  final bool isCentered;

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      decoration: BoxDecoration(
        color: colors.canvas,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: isCentered ? colors.oakShade : colors.hairlineSand,
        ),
        boxShadow: [
          BoxShadow(
            color: colors.charcoalInk.withValues(alpha: 0.06),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: ClosetTypography.tabular(
                textTheme.labelMedium?.copyWith(
                  color: colors.charcoalInk,
                  fontWeight: isCentered ? FontWeight.w700 : FontWeight.w600,
                ),
              ),
            ),
          ),
          if (isCentered) ...[
            const SizedBox(width: 6),
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(
                color: colors.terracotta,
                shape: BoxShape.circle,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _CabinetShell extends StatelessWidget {
  const _CabinetShell({
    required this.spec,
    required this.previewItems,
    required this.doorAngle,
    required this.drawerPull,
    required this.interiorDarkness,
    required this.colors,
    required this.textTheme,
  });

  final AtelierCabinetSpec spec;
  final List<GarmentItem> previewItems;
  final double doorAngle;
  final double drawerPull;
  final double interiorDarkness;
  final ClosetColors colors;
  final TextTheme textTheme;

  @override
  Widget build(BuildContext context) {
    final isArched = spec.style == AtelierCabinetStyle.archedSlats;

    return Column(
      children: [
        // Top cornice / crown molding
        Container(
          height: 16,
          margin: const EdgeInsets.symmetric(horizontal: 4),
          decoration: BoxDecoration(
            color: colors.honeyOak,
            borderRadius: isArched
                ? const BorderRadius.vertical(top: Radius.circular(28))
                : const BorderRadius.vertical(top: Radius.circular(6)),
            border: Border.all(color: colors.cabinetInk, width: 1.25),
            boxShadow: [
              BoxShadow(
                color: colors.oakShade.withValues(alpha: 0.35),
                offset: const Offset(0, 2),
                blurRadius: 0,
              ),
            ],
          ),
        ),
        // Main cabinet body
        Expanded(
          child: Container(
            margin: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              color: colors.honeyOak,
              border: Border.symmetric(
                vertical: BorderSide(color: colors.cabinetInk, width: 1.25),
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 8, 8, 6),
              child: _buildInteriorByStyle(),
            ),
          ),
        ),
        // Base plinth & wooden feet
        Container(
          height: 14,
          margin: const EdgeInsets.symmetric(horizontal: 6),
          decoration: BoxDecoration(
            color: colors.oakShade,
            border: Border.all(color: colors.cabinetInk, width: 1.25),
            borderRadius: const BorderRadius.vertical(
              bottom: Radius.circular(4),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _CabinetFoot(colors: colors),
              _CabinetFoot(colors: colors),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildInteriorByStyle() {
    switch (spec.style) {
      case AtelierCabinetStyle.drawers:
        return _DrawersCabinetBody(
          previewItems: previewItems,
          drawerPull: drawerPull,
          interiorDarkness: interiorDarkness,
          colors: colors,
        );
      case AtelierCabinetStyle.openShoeRack:
        return _OpenShoeRackBody(
          previewItems: previewItems,
          colors: colors,
        );
      case AtelierCabinetStyle.glassVelvetCase:
        return _GlassVelvetCaseBody(
          previewItems: previewItems,
          colors: colors,
        );
      case AtelierCabinetStyle.doubleDoor:
      case AtelierCabinetStyle.tallCoat:
      case AtelierCabinetStyle.rattanDoor:
      case AtelierCabinetStyle.archedSlats:
        return _SwingingDoorCabinetBody(
          style: spec.style,
          previewItems: previewItems,
          doorAngle: doorAngle,
          interiorDarkness: interiorDarkness,
          colors: colors,
        );
    }
  }
}

class _CabinetFoot extends StatelessWidget {
  const _CabinetFoot({required this.colors});

  final ClosetColors colors;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 16,
      height: 8,
      decoration: BoxDecoration(
        color: colors.oakShade,
        border: Border.all(color: colors.cabinetInk, width: 1.2),
        borderRadius: const BorderRadius.vertical(bottom: Radius.circular(4)),
      ),
    );
  }
}

class _SwingingDoorCabinetBody extends StatelessWidget {
  const _SwingingDoorCabinetBody({
    required this.style,
    required this.previewItems,
    required this.doorAngle,
    required this.interiorDarkness,
    required this.colors,
  });

  final AtelierCabinetStyle style;
  final List<GarmentItem> previewItems;
  final double doorAngle;
  final double interiorDarkness;
  final ClosetColors colors;

  @override
  Widget build(BuildContext context) {
    final isRattan = style == AtelierCabinetStyle.rattanDoor;
    final isSlats = style == AtelierCabinetStyle.archedSlats;

    return Stack(
      clipBehavior: Clip.none,
      children: [
        // Interior oak recess + spotlight + brass rod + hanging items
        Container(
          decoration: BoxDecoration(
            color: colors.oakInterior,
            border: Border.all(color: colors.cabinetInk, width: 1.1),
            gradient: RadialGradient(
              center: const Alignment(0, -0.85),
              radius: 1.15,
              colors: [
                colors.canvas.withValues(alpha: 0.65),
                colors.oakInterior,
              ],
            ),
          ),
          child: Column(
            children: [
              const SizedBox(height: 14),
              // Brushed brass hanging rod
              Container(
                height: 5,
                margin: const EdgeInsets.symmetric(horizontal: 6),
                decoration: BoxDecoration(
                  color: colors.brushedBrass,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: colors.cabinetInk, width: 0.9),
                ),
              ),
              Expanded(
                child: previewItems.isEmpty
                    ? Center(
                        child: Icon(
                          Icons.checkroom_outlined,
                          size: 32,
                          color: colors.oakShade.withValues(alpha: 0.45),
                        ),
                      )
                    : Stack(
                        fit: StackFit.expand,
                        children: [
                          // Subtle interior wooden floor depth at cabinet base
                          Positioned(
                            left: 0,
                            right: 0,
                            bottom: 0,
                            height: 20,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: colors.oakShade.withValues(alpha: 0.16),
                                border: Border(
                                  top: BorderSide(
                                    color: colors.oakShade.withValues(
                                      alpha: 0.35,
                                    ),
                                    width: 1,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(18, 0, 18, 12),
                            child: _AtelierHangingRack(
                              items: previewItems,
                              colors: colors,
                            ),
                          ),
                        ],
                      ),
              ),
            ],
          ),
        ),
        // Interior shadow veil that fades out as the doors swing open
        if (interiorDarkness > 0.005)
          Positioned.fill(
            child: IgnorePointer(
              child: ColoredBox(
                color: colors.cabinetInk.withValues(alpha: interiorDarkness),
              ),
            ),
          ),
        // Left & Right 3D swinging doors (open outward toward the viewer)
        Positioned.fill(
          child: Row(
            children: [
              Expanded(
                child: Transform(
                  alignment: Alignment.centerLeft,
                  transform: Matrix4.identity()
                    ..setEntry(3, 2, 0.0008)
                    ..rotateY(doorAngle),
                  child: _CabinetDoorPanel(
                    isLeft: true,
                    isRattan: isRattan,
                    isSlats: isSlats,
                    colors: colors,
                  ),
                ),
              ),
              Expanded(
                child: Transform(
                  alignment: Alignment.centerRight,
                  transform: Matrix4.identity()
                    ..setEntry(3, 2, 0.0008)
                    ..rotateY(-doorAngle),
                  child: _CabinetDoorPanel(
                    isLeft: false,
                    isRattan: isRattan,
                    isSlats: isSlats,
                    colors: colors,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

Color _atelierTintFor(GarmentItem item, ClosetColors colors) {
  if (item.colors.isEmpty) return colors.softStone;
  final raw = WardrobeCatalog.colorSwatch(item.colors.first);
  return Color.lerp(raw, colors.canvas, 0.24) ?? raw;
}

class _AtelierHangingRack extends StatelessWidget {
  const _AtelierHangingRack({
    required this.items,
    required this.colors,
  });

  final List<GarmentItem> items;
  final ClosetColors colors;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size.infinite,
      painter: _AtelierHangingRackPainter(items: items, colors: colors),
    );
  }
}

class _AtelierHangingRackPainter extends CustomPainter {
  const _AtelierHangingRackPainter({
    required this.items,
    required this.colors,
  });

  final List<GarmentItem> items;
  final ClosetColors colors;

  @override
  void paint(Canvas canvas, Size size) {
    if (items.isEmpty || size.width <= 0 || size.height <= 0) return;
    final count = items.length;
    final slotStep = count == 1 ? 0.0 : size.width / (count + 0.6);
    final garmentWidth = math.min(size.width * 0.42, 66.0);

    for (var i = 0; i < count; i++) {
      final cx = count == 1
          ? size.width / 2
          : (garmentWidth * 0.46) +
              i * ((size.width - garmentWidth * 0.92) / math.max(1, count - 1));
      final item = items[i];
      final tint = _atelierTintFor(item, colors);
      _drawHangerAndGarment(
        canvas: canvas,
        cx: cx,
        width: math.max(garmentWidth, slotStep * 1.15).clamp(36.0, 68.0),
        maxHeight: size.height,
        category: item.category,
        fillColor: tint,
      );
    }
  }

  void _drawHangerAndGarment({
    required Canvas canvas,
    required double cx,
    required double width,
    required double maxHeight,
    required String category,
    required Color fillColor,
  }) {
    final ink = Paint()
      ..color = colors.cabinetInk
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.25
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final hookPaint = Paint()
      ..color = colors.brushedBrass
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.45
      ..strokeCap = StrokeCap.round;

    // Brass hook gripping the rod at y = 0
    canvas.drawArc(
      Rect.fromCenter(center: Offset(cx, 3), width: 6.5, height: 6.5),
      math.pi,
      math.pi * 1.25,
      false,
      hookPaint,
    );
    canvas.drawLine(Offset(cx, 6), Offset(cx, 12), hookPaint);

    // Wooden hanger shoulders right at y = 12..21
    final shoulderSpan = width * 0.36;
    final hangerTop = 11.5;
    final shoulderY = 20.5;
    final hangerPath = Path()
      ..moveTo(cx, hangerTop)
      ..lineTo(cx - shoulderSpan, shoulderY)
      ..lineTo(cx + shoulderSpan, shoulderY)
      ..close();
    canvas.drawPath(hangerPath, Paint()..color = colors.oakShade);
    canvas.drawPath(hangerPath, ink..strokeWidth = 1.0);

    // Garment starts flush at hanger shoulders (zero gap!)
    final topY = shoulderY - 1.5;
    final bodyH = switch (category) {
      'dress' => math.min(maxHeight * 0.84, maxHeight - topY - 4),
      'outerwear' => math.min(maxHeight * 0.72, maxHeight - topY - 8),
      'skirt' => math.min(maxHeight * 0.50, maxHeight - topY - 14),
      _ => math.min(maxHeight * 0.56, maxHeight - topY - 12),
    };
    final bottomY = topY + bodyH;
    final fill = Paint()..color = fillColor;
    final stroke = ink..strokeWidth = 1.2;

    if (category == 'skirt') {
      final waistW = shoulderSpan * 0.85;
      final hemW = width * 0.44;
      final skirt = Path()
        ..moveTo(cx - waistW, topY)
        ..lineTo(cx + waistW, topY)
        ..lineTo(cx + hemW, bottomY)
        ..quadraticBezierTo(cx, bottomY + 5, cx - hemW, bottomY)
        ..close();
      canvas.drawPath(skirt, fill);
      canvas.drawPath(skirt, stroke);
      canvas.drawLine(
        Offset(cx - waistW, topY + 6),
        Offset(cx + waistW, topY + 6),
        stroke..strokeWidth = 0.9,
      );
      return;
    }

    if (category == 'dress') {
      final torsoW = shoulderSpan * 0.82;
      final hemW = width * 0.46;
      final waistY = topY + bodyH * 0.34;
      final dress = Path()
        ..moveTo(cx - torsoW * 0.42, topY)
        ..quadraticBezierTo(cx, topY + 7, cx + torsoW * 0.42, topY)
        ..lineTo(cx + torsoW, topY + 6)
        ..lineTo(cx + torsoW * 0.78, waistY)
        ..lineTo(cx + hemW, bottomY)
        ..quadraticBezierTo(cx, bottomY + 5, cx - hemW, bottomY)
        ..lineTo(cx - torsoW * 0.78, waistY)
        ..lineTo(cx - torsoW, topY + 6)
        ..close();
      canvas.drawPath(dress, fill);
      canvas.drawPath(dress, stroke);
      canvas.drawLine(
        Offset(cx - torsoW * 0.78, waistY),
        Offset(cx + torsoW * 0.78, waistY),
        stroke..strokeWidth = 0.85,
      );
      return;
    }

    // Top / Outerwear with natural sleeves & center placket
    final torsoW = width * 0.28;
    final sleeveDrop = category == 'outerwear' ? bodyH * 0.68 : bodyH * 0.56;
    final sleeveOut = width * 0.47;
    final garment = Path()
      ..moveTo(cx - torsoW * 0.45, topY)
      ..quadraticBezierTo(cx, topY + 6, cx + torsoW * 0.45, topY)
      ..lineTo(cx + shoulderSpan * 0.92, topY + 5)
      ..lineTo(cx + sleeveOut, topY + sleeveDrop)
      ..lineTo(cx + torsoW * 1.15, topY + sleeveDrop + 2)
      ..lineTo(cx + torsoW, topY + 24)
      ..lineTo(cx + torsoW * 1.04, bottomY)
      ..quadraticBezierTo(cx, bottomY + 3, cx - torsoW * 1.04, bottomY)
      ..lineTo(cx - torsoW, topY + 24)
      ..lineTo(cx - torsoW * 1.15, topY + sleeveDrop + 2)
      ..lineTo(cx - sleeveOut, topY + sleeveDrop)
      ..lineTo(cx - shoulderSpan * 0.92, topY + 5)
      ..close();
    canvas.drawPath(garment, fill);
    canvas.drawPath(garment, stroke);
    // Subtle collar/placket line
    canvas.drawLine(
      Offset(cx, topY + 6),
      Offset(cx, bottomY - 4),
      stroke..strokeWidth = 0.85,
    );
  }

  @override
  bool shouldRepaint(_AtelierHangingRackPainter oldDelegate) =>
      oldDelegate.items != items || oldDelegate.colors != colors;
}

class _CabinetDoorPanel extends StatelessWidget {
  const _CabinetDoorPanel({
    required this.isLeft,
    required this.isRattan,
    required this.isSlats,
    required this.colors,
  });

  final bool isLeft;
  final bool isRattan;
  final bool isSlats;
  final ClosetColors colors;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: colors.honeyOak,
        border: Border.all(color: colors.cabinetInk, width: 1.1),
        boxShadow: [
          BoxShadow(
            color: colors.cabinetInk.withValues(alpha: 0.16),
            blurRadius: 8,
            offset: Offset(isLeft ? 3 : -3, 2),
          ),
        ],
      ),
      padding: const EdgeInsets.all(6),
      child: Stack(
        children: [
          Positioned.fill(
            child: CustomPaint(
              painter: _DoorTexturePainter(
                isRattan: isRattan,
                isSlats: isSlats,
                shadeColor: colors.oakShade,
                interiorColor: colors.oakInterior,
                inkColor: colors.cabinetInk,
              ),
            ),
          ),
          Align(
            alignment: isLeft ? Alignment.centerRight : Alignment.centerLeft,
            child: Container(
              width: 4,
              height: 28,
              margin: const EdgeInsets.symmetric(horizontal: 2),
              decoration: BoxDecoration(
                color: colors.brushedBrass,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: colors.cabinetInk, width: 0.8),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DrawersCabinetBody extends StatelessWidget {
  const _DrawersCabinetBody({
    required this.previewItems,
    required this.drawerPull,
    required this.interiorDarkness,
    required this.colors,
  });

  final List<GarmentItem> previewItems;
  final double drawerPull;
  final double interiorDarkness;
  final ClosetColors colors;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: colors.oakInterior,
        border: Border.all(color: colors.cabinetInk, width: 1.1),
      ),
      padding: const EdgeInsets.all(6),
      child: Column(
        children: [
          // Top openable preview recess
          Expanded(
            flex: 5,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Container(
                  decoration: BoxDecoration(
                    color: colors.oakInterior,
                    border: Border.all(color: colors.cabinetInk, width: 1),
                  ),
                  padding: const EdgeInsets.all(6),
                  child: previewItems.isEmpty
                      ? Center(
                          child: Icon(
                            Icons.dry_cleaning_outlined,
                            color: colors.oakShade.withValues(alpha: 0.5),
                          ),
                        )
                      : Row(
                          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                          children: [
                            for (final item in previewItems.take(3))
                              Expanded(
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 4,
                                    vertical: 8,
                                  ),
                                  child: CustomPaint(
                                    size: Size.infinite,
                                    painter: _FoldedStackPainter(
                                      fillColor: _atelierTintFor(item, colors),
                                      inkColor: colors.cabinetInk,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                ),
                if (interiorDarkness > 0.005)
                  Positioned.fill(
                    child: IgnorePointer(
                      child: ColoredBox(
                        color: colors.cabinetInk.withValues(
                          alpha: interiorDarkness,
                        ),
                      ),
                    ),
                  ),
                // Sliding top drawer front
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: -drawerPull * 14,
                  top: drawerPull * 54,
                  child: _DrawerFront(colors: colors),
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Expanded(flex: 3, child: _DrawerFront(colors: colors)),
          const SizedBox(height: 6),
          Expanded(flex: 3, child: _DrawerFront(colors: colors)),
        ],
      ),
    );
  }
}

class _DrawerFront extends StatelessWidget {
  const _DrawerFront({required this.colors});

  final ClosetColors colors;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: colors.honeyOak,
        border: Border.all(color: colors.cabinetInk, width: 1.1),
        borderRadius: BorderRadius.circular(3),
      ),
      child: Center(
        child: Container(
          width: 34,
          height: 5,
          decoration: BoxDecoration(
            color: colors.brushedBrass,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: colors.cabinetInk, width: 0.8),
          ),
        ),
      ),
    );
  }
}

class _OpenShoeRackBody extends StatelessWidget {
  const _OpenShoeRackBody({
    required this.previewItems,
    required this.colors,
  });

  final List<GarmentItem> previewItems;
  final ClosetColors colors;

  @override
  Widget build(BuildContext context) {
    final topRow = previewItems.take(2).toList(growable: false);
    final midRow = previewItems.skip(2).take(2).toList(growable: false);
    final botRow = previewItems.skip(4).take(1).toList(growable: false);

    Widget buildShelf(List<GarmentItem> rowItems) {
      return Expanded(
        child: Column(
          children: [
            Expanded(
              child: rowItems.isEmpty
                  ? const SizedBox.shrink()
                  : Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        for (final item in rowItems)
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.all(6),
                              child: CustomPaint(
                                size: Size.infinite,
                                painter: _ShoeSilhouettePainter(
                                  fillColor: _atelierTintFor(item, colors),
                                  soleColor: colors.canvas,
                                  inkColor: colors.cabinetInk,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
            ),
            Container(
              height: 6,
              decoration: BoxDecoration(
                color: colors.oakShade,
                border: Border.all(color: colors.cabinetInk, width: 0.9),
              ),
            ),
          ],
        ),
      );
    }

    return Container(
      decoration: BoxDecoration(
        color: colors.oakInterior,
        border: Border.all(color: colors.cabinetInk, width: 1.1),
      ),
      padding: const EdgeInsets.fromLTRB(6, 6, 6, 4),
      child: Column(
        children: [
          buildShelf(topRow),
          const SizedBox(height: 4),
          buildShelf(midRow),
          const SizedBox(height: 4),
          buildShelf(botRow),
        ],
      ),
    );
  }
}

class _GlassVelvetCaseBody extends StatelessWidget {
  const _GlassVelvetCaseBody({
    required this.previewItems,
    required this.colors,
  });

  final List<GarmentItem> previewItems;
  final ClosetColors colors;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: colors.softStone,
        border: Border.all(color: colors.cabinetInk, width: 1.1),
      ),
      child: Stack(
        children: [
          Padding(
            padding: const EdgeInsets.all(8),
            child: Column(
              children: [
                Expanded(
                  child: Container(
                    decoration: BoxDecoration(
                      color: colors.canvas,
                      borderRadius: BorderRadius.circular(4),
                      border: Border.all(color: colors.hairlineSand),
                    ),
                    padding: const EdgeInsets.all(4),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        for (var i = 0;
                            i < previewItems.take(3).length;
                            i++)
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.all(6),
                              child: CustomPaint(
                                size: Size.infinite,
                                painter: _AccessorySilhouettePainter(
                                  variant: i,
                                  fillColor: _atelierTintFor(
                                    previewItems[i],
                                    colors,
                                  ),
                                  inkColor: colors.cabinetInk,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: Container(
                    decoration: BoxDecoration(
                      color: colors.canvas,
                      borderRadius: BorderRadius.circular(4),
                      border: Border.all(color: colors.hairlineSand),
                    ),
                    padding: const EdgeInsets.all(4),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        for (var i = 0;
                            i < previewItems.skip(3).take(2).length;
                            i++)
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.all(6),
                              child: CustomPaint(
                                size: Size.infinite,
                                painter: _AccessorySilhouettePainter(
                                  variant: i + 1,
                                  fillColor: _atelierTintFor(
                                    previewItems.skip(3).elementAt(i),
                                    colors,
                                  ),
                                  inkColor: colors.cabinetInk,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          // Subtle diagonal glass reflection
          IgnorePointer(
            child: CustomPaint(
              size: Size.infinite,
              painter: _GlassSheenPainter(colors.canvas),
            ),
          ),
        ],
      ),
    );
  }
}

class _FoldedStackPainter extends CustomPainter {
  const _FoldedStackPainter({
    required this.fillColor,
    required this.inkColor,
  });

  final Color fillColor;
  final Color inkColor;

  @override
  void paint(Canvas canvas, Size size) {
    final w = math.min(size.width * 0.86, 48.0);
    final h = math.min(size.height * 0.72, 42.0);
    final left = (size.width - w) / 2;
    final top = (size.height - h) / 2;
    final rect = RRect.fromRectAndRadius(
      Rect.fromLTWH(left, top, w, h),
      const Radius.circular(6),
    );
    final ink = Paint()
      ..color = inkColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.1;
    canvas.drawRRect(rect, Paint()..color = fillColor);
    canvas.drawRRect(rect, ink);
    canvas.drawLine(
      Offset(left + 4, top + h * 0.45),
      Offset(left + w - 4, top + h * 0.45),
      ink..strokeWidth = 0.85,
    );
  }

  @override
  bool shouldRepaint(_FoldedStackPainter oldDelegate) =>
      oldDelegate.fillColor != fillColor || oldDelegate.inkColor != inkColor;
}

class _ShoeSilhouettePainter extends CustomPainter {
  const _ShoeSilhouettePainter({
    required this.fillColor,
    required this.soleColor,
    required this.inkColor,
  });

  final Color fillColor;
  final Color soleColor;
  final Color inkColor;

  @override
  void paint(Canvas canvas, Size size) {
    final w = math.min(size.width * 0.78, 56.0);
    final h = math.min(size.height * 0.65, 30.0);
    final left = (size.width - w) / 2;
    final bottom = size.height - 2;
    final top = bottom - h;

    final upper = Path()
      ..moveTo(left + w * 0.08, bottom - 4)
      ..lineTo(left + w * 0.12, top + h * 0.2)
      ..lineTo(left + w * 0.38, top + h * 0.25)
      ..quadraticBezierTo(left + w * 0.56, top + h * 0.52, left + w * 0.82, top + h * 0.56)
      ..quadraticBezierTo(left + w, top + h * 0.64, left + w * 0.96, bottom - 4)
      ..close();
    final ink = Paint()
      ..color = inkColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.1
      ..strokeJoin = StrokeJoin.round;

    canvas.drawPath(upper, Paint()..color = fillColor);
    canvas.drawPath(upper, ink);
    final sole = Rect.fromLTWH(left + w * 0.06, bottom - 4, w * 0.9, 4);
    canvas.drawRect(sole, Paint()..color = soleColor);
    canvas.drawRect(sole, ink..strokeWidth = 0.9);
  }

  @override
  bool shouldRepaint(_ShoeSilhouettePainter oldDelegate) =>
      oldDelegate.fillColor != fillColor;
}

class _AccessorySilhouettePainter extends CustomPainter {
  const _AccessorySilhouettePainter({
    required this.variant,
    required this.fillColor,
    required this.inkColor,
  });

  final int variant;
  final Color fillColor;
  final Color inkColor;

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final cy = size.height / 2;
    final s = math.min(size.width, size.height) * 0.38;
    final fill = Paint()..color = fillColor;
    final ink = Paint()
      ..color = inkColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.1;

    if (variant % 2 == 0) {
      // Structured handbag silhouette
      canvas.drawArc(
        Rect.fromCenter(center: Offset(cx, cy - s * 0.45), width: s * 0.85, height: s * 0.7),
        math.pi,
        math.pi,
        false,
        ink,
      );
      final body = RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset(cx, cy + s * 0.2), width: s * 1.35, height: s * 0.95),
        const Radius.circular(5),
      );
      canvas.drawRRect(body, fill);
      canvas.drawRRect(body, ink);
    } else {
      // Folded scarf / hat accent
      final circle = Rect.fromCircle(center: Offset(cx, cy), radius: s * 0.68);
      canvas.drawOval(circle, fill);
      canvas.drawOval(circle, ink);
    }
  }

  @override
  bool shouldRepaint(_AccessorySilhouettePainter oldDelegate) =>
      oldDelegate.variant != variant || oldDelegate.fillColor != fillColor;
}

class _DoorTexturePainter extends CustomPainter {
  const _DoorTexturePainter({
    required this.isRattan,
    required this.isSlats,
    required this.shadeColor,
    required this.interiorColor,
    required this.inkColor,
  });

  final bool isRattan;
  final bool isSlats;
  final Color shadeColor;
  final Color interiorColor;
  final Color inkColor;

  @override
  void paint(Canvas canvas, Size size) {
    final inset = Rect.fromLTWH(2, 2, size.width - 4, size.height - 4);
    final framePaint = Paint()
      ..color = inkColor.withValues(alpha: 0.6)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;

    if (isRattan) {
      canvas.drawRect(inset, Paint()..color = interiorColor.withValues(alpha: 0.85));
      canvas.drawRect(inset, framePaint);
      final weavePaint = Paint()
        ..color = shadeColor.withValues(alpha: 0.55)
        ..strokeWidth = 0.9;
      for (double y = inset.top + 8; y < inset.bottom; y += 8) {
        canvas.drawLine(
          Offset(inset.left, y),
          Offset(inset.right, y),
          weavePaint,
        );
      }
      for (double x = inset.left + 8; x < inset.right; x += 8) {
        canvas.drawLine(
          Offset(x, inset.top),
          Offset(x, inset.bottom),
          weavePaint,
        );
      }
    } else if (isSlats) {
      canvas.drawRect(inset, framePaint);
      final slatPaint = Paint()
        ..color = shadeColor.withValues(alpha: 0.6)
        ..strokeWidth = 1.1;
      for (double x = inset.left + 6; x < inset.right; x += 7) {
        canvas.drawLine(
          Offset(x, inset.top + 2),
          Offset(x, inset.bottom - 2),
          slatPaint,
        );
      }
    } else {
      // Classic upper & lower inset wood panels
      final split = inset.height * 0.56;
      final topPanel = Rect.fromLTWH(
        inset.left,
        inset.top,
        inset.width,
        split - 4,
      );
      final bottomPanel = Rect.fromLTWH(
        inset.left,
        inset.top + split + 4,
        inset.width,
        inset.height - split - 4,
      );
      canvas.drawRect(topPanel, framePaint);
      canvas.drawRect(bottomPanel, framePaint);
    }
  }

  @override
  bool shouldRepaint(_DoorTexturePainter oldDelegate) =>
      oldDelegate.isRattan != isRattan || oldDelegate.isSlats != isSlats;
}

class _GlassSheenPainter extends CustomPainter {
  const _GlassSheenPainter(this.sheenColor);

  final Color sheenColor;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(size.width * 0.15, 0)
      ..lineTo(size.width * 0.38, 0)
      ..lineTo(size.width * 0.08, size.height)
      ..lineTo(0, size.height)
      ..lineTo(0, size.height * 0.65)
      ..close();
    canvas.drawPath(
      path,
      Paint()..color = sheenColor.withValues(alpha: 0.24),
    );
  }

  @override
  bool shouldRepaint(_GlassSheenPainter oldDelegate) => false;
}
