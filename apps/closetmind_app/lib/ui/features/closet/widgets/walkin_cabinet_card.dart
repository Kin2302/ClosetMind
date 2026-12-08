import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

import '../../../../domain/models/garment_item.dart';
import '../../../../domain/models/wardrobe_catalog.dart';
import '../../../core/theme/closet_colors.dart';
import '../../../core/theme/closet_typography.dart';
import 'atelier_cabinet_catalog.dart';

part 'walkin_cabinet_bodies.dart';
part 'walkin_cabinet_painters.dart';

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

Color _atelierTintFor(GarmentItem item, ClosetColors colors) {
  if (item.colors.isEmpty) return colors.softStone;
  final raw = WardrobeCatalog.colorSwatch(item.colors.first);
  return Color.lerp(raw, colors.canvas, 0.24) ?? raw;
}
