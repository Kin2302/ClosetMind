import 'dart:ui' show PathMetric;

import 'package:flutter/material.dart';

import '../../../../domain/models/garment_item.dart';
import '../../../../domain/models/planner_models.dart';
import '../../../core/theme/closet_colors.dart';
import '../../closet/widgets/garment_card.dart';

IconData weatherIcon(String conditionCode) => switch (conditionCode) {
  'clear' => Icons.wb_sunny_outlined,
  'partly_cloudy' => Icons.wb_cloudy_outlined,
  'cloudy' => Icons.cloud_outlined,
  'fog' => Icons.foggy,
  'drizzle' || 'rain' => Icons.umbrella_outlined,
  'snow' => Icons.ac_unit,
  'storm' => Icons.thunderstorm_outlined,
  _ => Icons.thermostat_outlined,
};

/// Thẻ phối đồ Atelier:
/// - Chế độ mặc định (`interactive == false`): dùng trong `QuickSuggestionSheet`, giữ giải thích inline.
/// - Chế độ Lookbook (`interactive == true`): khung viền kép giấy kem Atelier, nút `💡` & `+`,
///   bố cục flat-lay thông minh 2–6 món, chạm trực tiếp vào món để đổi/bỏ món.
class OutfitEditorialCard extends StatelessWidget {
  const OutfitEditorialCard({
    super.key,
    required this.look,
    required this.itemsById,
    this.hasAdjacentRepeat = false,
    this.interactive = false,
    this.showInlineRationale = true,
    this.isManuallyEdited = false,
    this.selectedGarmentId,
    this.removableGarmentIds = const {},
    this.onTapGarment,
    this.onRemoveGarment,
    this.onOpenRationale,
    this.onTapAddGarment,
  });

  final OutfitLook look;
  final Map<String, GarmentItem> itemsById;
  final bool hasAdjacentRepeat;
  final bool interactive;
  final bool showInlineRationale;
  final bool isManuallyEdited;
  final String? selectedGarmentId;
  final Set<String> removableGarmentIds;
  final ValueChanged<String>? onTapGarment;
  final ValueChanged<String>? onRemoveGarment;
  final VoidCallback? onOpenRationale;
  final VoidCallback? onTapAddGarment;

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;
    final garments = [
      for (final id in look.itemIds)
        if (itemsById[id] != null) itemsById[id]!,
    ];

    if (!interactive) {
      return _buildStaticCard(context, colors, textTheme, garments);
    }

    return Semantics(
      container: true,
      child: Container(
        decoration: BoxDecoration(
          color: colors.oakInterior.withValues(alpha: 0.48),
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: colors.cabinetInk, width: 1.2),
        ),
        padding: const EdgeInsets.all(4),
        child: Container(
          decoration: BoxDecoration(
            color: colors.runway,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: colors.oakShade.withValues(alpha: 0.65)),
          ),
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  if (isManuallyEdited)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: colors.terracottaWash,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: colors.terracotta.withValues(alpha: 0.5),
                        ),
                      ),
                      child: Text(
                        'Đã chỉnh tay',
                        style: textTheme.labelMedium?.copyWith(
                          color: colors.deepTerracottaInk,
                        ),
                      ),
                    ),
                  const Spacer(),
                  if (onOpenRationale != null)
                    _BoardCornerButton(
                      key: const Key('outfit_rationale_button'),
                      tooltip: 'Giải thích phối đồ',
                      icon: Icons.lightbulb_outline_rounded,
                      background: colors.warmPebble,
                      foreground: colors.charcoalInk,
                      borderColor: colors.hairlineSand,
                      onTap: onOpenRationale!,
                    ),
                  if (onTapAddGarment != null)
                    _BoardCornerButton(
                      key: const Key('outfit_add_item_button'),
                      tooltip: 'Thêm món vào bộ',
                      icon: Icons.add_rounded,
                      background: colors.oakInterior,
                      foreground: colors.cabinetInk,
                      borderColor: colors.oakShade,
                      onTap: onTapAddGarment!,
                    ),
                ],
              ),
              const SizedBox(height: 6),
              _AtelierFlatLayGrid(
                garments: garments,
                selectedGarmentId: selectedGarmentId,
                removableGarmentIds: removableGarmentIds,
                onTapGarment: onTapGarment,
                onRemoveGarment: onRemoveGarment,
              ),
              const SizedBox(height: 10),
              Text(
                garments.map((e) => e.name).join(' · '),
                style: textTheme.bodyMedium?.copyWith(
                  color: colors.charcoalInk,
                  fontWeight: FontWeight.w500,
                ),
              ),
              if (hasAdjacentRepeat) ...[
                const SizedBox(height: 6),
                Row(
                  children: [
                    Icon(Icons.info_outline, size: 15, color: colors.warmUmber),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'Có món chính giống ngày kề bên vì tủ còn ít lựa chọn.',
                        style: textTheme.bodySmall,
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildStaticCard(
    BuildContext context,
    ClosetColors colors,
    TextTheme textTheme,
    List<GarmentItem> garments,
  ) {
    final tiles = garments.take(4).toList();
    final names = garments.map((e) => e.name).join(' · ');

    Widget tile(int index) {
      if (index >= tiles.length) return const Expanded(child: SizedBox.shrink());
      return Expanded(
        child: AspectRatio(
          aspectRatio: 1,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: ColoredBox(
              color: colors.softStone,
              child: GarmentImage(item: tiles[index]),
            ),
          ),
        ),
      );
    }

    return Semantics(
      container: true,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: colors.canvas,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: colors.hairlineSand),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ExcludeSemantics(
              child: Column(
                children: [
                  Row(children: [tile(0), const SizedBox(width: 8), tile(1)]),
                  const SizedBox(height: 8),
                  Row(children: [tile(2), const SizedBox(width: 8), tile(3)]),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Text(names, style: textTheme.titleMedium),
            if (garments.length > 4)
              Text(
                '+${garments.length - 4} món khác',
                style: textTheme.bodySmall,
              ),
            if (showInlineRationale &&
                (look.explanation.isNotEmpty || look.styleBadges.isNotEmpty)) ...[
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: colors.terracottaWash,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (look.explanation.isNotEmpty)
                      Text(
                        look.explanation,
                        style: textTheme.bodyMedium?.copyWith(
                          color: colors.deepTerracottaInk,
                        ),
                      ),
                    if (look.styleBadges.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final badge in look.styleBadges)
                            _Badge(label: badge),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ],
            if (hasAdjacentRepeat) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  Icon(Icons.info_outline, size: 16, color: colors.warmUmber),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Có món chính giống ngày kề bên vì tủ còn ít lựa chọn.',
                      style: textTheme.bodySmall,
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _BoardCornerButton extends StatelessWidget {
  const _BoardCornerButton({
    super.key,
    required this.tooltip,
    required this.icon,
    required this.background,
    required this.foreground,
    required this.borderColor,
    required this.onTap,
  });

  final String tooltip;
  final IconData icon;
  final Color background;
  final Color foreground;
  final Color borderColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: tooltip,
      child: Tooltip(
        message: tooltip,
        excludeFromSemantics: true,
        child: InkResponse(
          onTap: onTap,
          radius: 24,
          child: SizedBox(
            width: 48,
            height: 48,
            child: Center(
              child: Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: background,
                  shape: BoxShape.circle,
                  border: Border.all(color: borderColor),
                ),
                child: Icon(icon, size: 20, color: foreground),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _AtelierFlatLayGrid extends StatelessWidget {
  const _AtelierFlatLayGrid({
    required this.garments,
    required this.selectedGarmentId,
    required this.removableGarmentIds,
    required this.onTapGarment,
    required this.onRemoveGarment,
  });

  final List<GarmentItem> garments;
  final String? selectedGarmentId;
  final Set<String> removableGarmentIds;
  final ValueChanged<String>? onTapGarment;
  final ValueChanged<String>? onRemoveGarment;

  static const Set<String> _primaryCategories = {
    'top',
    'pants',
    'skirt',
    'dress',
  };

  @override
  Widget build(BuildContext context) {
    if (garments.isEmpty) return const SizedBox.shrink();

    final primary = <GarmentItem>[];
    final secondary = <GarmentItem>[];
    for (final item in garments) {
      if (_primaryCategories.contains(item.category)) {
        primary.add(item);
      } else {
        secondary.add(item);
      }
    }

    // Sắp xếp 2 hàng cân đối theo nhóm món (2–6 món):
    // Hàng chính: món chính (tối đa 3 món/hàng); hàng phụ: áo khoác, giày, phụ kiện.
    final rows = <List<GarmentItem>>[];
    if (primary.isNotEmpty && secondary.isNotEmpty) {
      if (primary.length <= 3 && secondary.length <= 3) {
        rows.add(primary);
        rows.add(secondary);
      } else {
        rows.add(garments.take(3).toList());
        rows.add(garments.skip(3).take(3).toList());
      }
    } else if (garments.length <= 2) {
      rows.add(garments);
    } else {
      final split = (garments.length / 2).ceil();
      rows.add(garments.take(split).toList());
      rows.add(garments.skip(split).toList());
    }

    Widget buildTile(GarmentItem item, double aspectRatio) {
      return Expanded(
        child: AspectRatio(
          aspectRatio: aspectRatio,
          child: _InteractiveGarmentTile(
            key: ValueKey('flatlay_${item.id}'),
            item: item,
            isSelected: item.id == selectedGarmentId,
            canRemove: removableGarmentIds.contains(item.id),
            onTap: onTapGarment == null ? null : () => onTapGarment!(item.id),
            onRemove: onRemoveGarment == null
                ? null
                : () => onRemoveGarment!(item.id),
          ),
        ),
      );
    }

    return Column(
      children: [
        for (var r = 0; r < rows.length; r++) ...[
          if (r > 0) const SizedBox(height: 10),
          Row(
            children: [
              for (var c = 0; c < rows[r].length; c++) ...[
                if (c > 0) const SizedBox(width: 10),
                buildTile(
                  rows[r][c],
                  r == 0 && rows[r].length <= 2 ? 0.96 : 1.05,
                ),
              ],
            ],
          ),
        ],
      ],
    );
  }
}

class _InteractiveGarmentTile extends StatelessWidget {
  const _InteractiveGarmentTile({
    super.key,
    required this.item,
    required this.isSelected,
    required this.canRemove,
    required this.onTap,
    required this.onRemove,
  });

  final GarmentItem item;
  final bool isSelected;
  final bool canRemove;
  final VoidCallback? onTap;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);

    final tileBody = Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(
          child: Semantics(
            button: true,
            selected: isSelected,
            label: '${item.name}, chạm để đổi món',
            excludeSemantics: true,
            child: Material(
              color: isSelected
                  ? colors.terracottaWash.withValues(alpha: 0.65)
                  : colors.softStone,
              borderRadius: BorderRadius.circular(14),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                key: Key('outfit_tile_${item.id}'),
                onTap: onTap,
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: GarmentImage(item: item),
                ),
              ),
            ),
          ),
        ),
        if (isSelected)
          Positioned.fill(
            child: IgnorePointer(
              child: CustomPaint(
                painter: _DashedBorderPainter(
                  color: colors.terracotta,
                  radius: 14,
                ),
              ),
            ),
          ),
        if (isSelected)
          Positioned(
            top: 6,
            right: 6,
            child: IgnorePointer(
              child: Container(
                width: 26,
                height: 26,
                decoration: BoxDecoration(
                  color: colors.terracotta,
                  shape: BoxShape.circle,
                  border: Border.all(color: colors.canvas, width: 1.5),
                ),
                child: Icon(
                  Icons.sync_rounded,
                  size: 15,
                  color: colors.canvas,
                ),
              ),
            ),
          ),
        if (isSelected && canRemove && onRemove != null)
          Positioned(
            top: 0,
            left: 0,
            child: Semantics(
              button: true,
              label: 'Bỏ ${item.name}',
              child: Tooltip(
                message: 'Bỏ ${item.name}',
                excludeFromSemantics: true,
                child: InkResponse(
                  key: Key('remove_garment_${item.id}'),
                  onTap: onRemove,
                  radius: 24,
                  child: SizedBox(
                    width: 48,
                    height: 48,
                    child: Align(
                      alignment: Alignment.topLeft,
                      child: Padding(
                        padding: const EdgeInsets.all(6),
                        child: Container(
                          width: 26,
                          height: 26,
                          decoration: BoxDecoration(
                            color: colors.crimsonContainer,
                            shape: BoxShape.circle,
                            border: Border.all(color: colors.crimson, width: 1),
                          ),
                          child: Icon(
                            Icons.close_rounded,
                            size: 15,
                            color: colors.crimson,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );

    if (disableAnimations) return tileBody;

    return TweenAnimationBuilder<double>(
      key: ValueKey('pulse_${item.id}'),
      tween: Tween<double>(begin: 0.96, end: 1.0),
      duration: const Duration(milliseconds: 160),
      curve: Curves.easeOutCubic,
      builder: (context, scale, child) => Transform.scale(
        scale: scale,
        child: child,
      ),
      child: tileBody,
    );
  }
}

class _DashedBorderPainter extends CustomPainter {
  const _DashedBorderPainter({required this.color, required this.radius});

  final Color color;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6;
    final path = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          Offset.zero & size,
          Radius.circular(radius),
        ),
      );
    const dashWidth = 5.0;
    const dashSpace = 4.0;
    for (final PathMetric metric in path.computeMetrics()) {
      var distance = 0.0;
      while (distance < metric.length) {
        final next = (distance + dashWidth).clamp(0.0, metric.length);
        canvas.drawPath(metric.extractPath(distance, next), paint);
        distance += dashWidth + dashSpace;
      }
    }
  }

  @override
  bool shouldRepaint(_DashedBorderPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.radius != radius;
}

class _Badge extends StatelessWidget {
  const _Badge({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: colors.canvas,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: colors.terracotta.withValues(alpha: 0.45)),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelMedium?.copyWith(
          color: colors.deepTerracottaInk,
        ),
      ),
    );
  }
}
