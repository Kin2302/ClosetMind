import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../../data/services/try_on_service.dart';
import '../../../../domain/models/garment_item.dart';
import '../../../../domain/models/wardrobe_catalog.dart';
import '../../../core/theme/closet_colors.dart';
import '../../../core/theme/closet_typography.dart';
import '../../../core/widgets/tactile_button.dart';
import '../../try_on/view_models/try_on_view_model.dart';
import '../view_models/closet_view_model.dart';
import '../widgets/atelier_cabinet_catalog.dart';
import '../widgets/garment_card.dart';

/// Full-screen interior view of one Atelier cabinet (`docs/atelier/01b-closet-cabinet-inside.jpg`).
///
/// Supports 2 mutually exclusive modes toggled from the top-right button:
/// 1. **Hanger / Display Mode (default):** Brushed-brass rod + wooden hangers
///    connected directly to rounded Lookbook garment cards, plus quick info & `Thử AI`.
/// 2. **Grid Mode:** Full-height cream shelf 2-column grid filling the cabinet.
class CabinetInsideScreen extends StatefulWidget {
  const CabinetInsideScreen({
    super.key,
    required this.category,
  });

  final String category;

  @override
  State<CabinetInsideScreen> createState() => _CabinetInsideScreenState();
}

class _CabinetInsideScreenState extends State<CabinetInsideScreen> {
  final PageController _pagerController = PageController(
    viewportFraction: 0.68,
  );
  bool _isGridMode = false;
  int _activeIndex = 0;

  @override
  void dispose() {
    _pagerController.dispose();
    super.dispose();
  }

  List<GarmentItem> _orderedItems(List<GarmentItem> categoryItems) {
    final sorted = List<GarmentItem>.from(categoryItems)
      ..sort((a, b) {
        if (a.isFavorite != b.isFavorite) {
          return a.isFavorite ? -1 : 1;
        }
        return b.wearCount.compareTo(a.wearCount);
      });
    return sorted;
  }

  void _openTryOnForItem(GarmentItem item) {
    final tryOnVm = context.read<TryOnViewModel>();
    final ok = tryOnVm.selectOutfitByIds([item.id]);
    if (!ok) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text('Món đồ này chưa hỗ trợ thử đồ AI.'),
          ),
        );
      return;
    }
    context.go('/try-on');
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final vm = context.watch<ClosetViewModel>();
    final spec = AtelierCabinetCatalog.specFor(widget.category);
    final rawItems = vm.items
        .where((item) => item.category == spec.category)
        .toList(growable: false);
    final items = _orderedItems(rawItems);
    final safeIndex = items.isEmpty ? 0 : _activeIndex.clamp(0, items.length - 1);

    return Scaffold(
      backgroundColor: colors.honeyOak,
      body: Row(
        children: [
          _SideWoodPillar(colors: colors, isLeft: true),
          Expanded(
            child: Column(
              children: [
                _WoodenHeaderBar(
                  title: '${spec.label} · ${items.length}',
                  isGridMode: _isGridMode,
                  categoryLabel: spec.label,
                  onBack: () => context.pop(),
                  onToggleView: () =>
                      setState(() => _isGridMode = !_isGridMode),
                  onAdd: () =>
                      context.push('/closet/add?category=${spec.category}'),
                ),
                Expanded(
                  child: Container(
                    color: colors.oakInterior,
                    child: items.isEmpty
                        ? _EmptyCabinetInterior(
                            spec: spec,
                            colors: colors,
                            textTheme: textTheme,
                            onAdd: () => context.push(
                              '/closet/add?category=${spec.category}',
                            ),
                          )
                        : AnimatedSwitcher(
                            duration: disableAnimations
                                ? Duration.zero
                                : const Duration(milliseconds: 200),
                            child: _isGridMode
                                ? _FullHeightGridMode(
                                    key: const ValueKey('cabinet_grid_mode'),
                                    items: items,
                                    onTapItem: (item) =>
                                        context.push('/closet/item/${item.id}'),
                                    onToggleFavorite: vm.toggleFavorite,
                                  )
                                : _FullScreenHangerMode(
                                    key: const ValueKey('cabinet_hanger_mode'),
                                    spec: spec,
                                    items: items,
                                    activeIndex: safeIndex,
                                    controller: _pagerController,
                                    onPageChanged: (index) =>
                                        setState(() => _activeIndex = index),
                                    onTapItem: (index, item) {
                                      if (index == safeIndex) {
                                        context.push('/closet/item/${item.id}');
                                      } else if (disableAnimations) {
                                        _pagerController.jumpToPage(index);
                                      } else {
                                        _pagerController.animateToPage(
                                          index,
                                          duration: const Duration(
                                            milliseconds: 240,
                                          ),
                                          curve: Curves.easeOutCubic,
                                        );
                                      }
                                    },
                                    onOpenDetail: (item) =>
                                        context.push('/closet/item/${item.id}'),
                                    onToggleFavorite: vm.toggleFavorite,
                                    onTryOn: _openTryOnForItem,
                                  ),
                          ),
                  ),
                ),
              ],
            ),
          ),
          _SideWoodPillar(colors: colors, isLeft: false),
        ],
      ),
    );
  }
}

class _SideWoodPillar extends StatelessWidget {
  const _SideWoodPillar({required this.colors, required this.isLeft});

  final ClosetColors colors;
  final bool isLeft;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 10,
      decoration: BoxDecoration(
        color: colors.honeyOak,
        border: Border(
          right: isLeft
              ? BorderSide(color: colors.cabinetInk, width: 1.1)
              : BorderSide.none,
          left: !isLeft
              ? BorderSide(color: colors.cabinetInk, width: 1.1)
              : BorderSide.none,
        ),
      ),
    );
  }
}

class _WoodenHeaderBar extends StatelessWidget {
  const _WoodenHeaderBar({
    required this.title,
    required this.isGridMode,
    required this.categoryLabel,
    required this.onBack,
    required this.onToggleView,
    required this.onAdd,
  });

  final String title;
  final bool isGridMode;
  final String categoryLabel;
  final VoidCallback onBack;
  final VoidCallback onToggleView;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;

    return Container(
      decoration: BoxDecoration(
        color: colors.honeyOak,
        border: Border(
          bottom: BorderSide(color: colors.cabinetInk, width: 1.25),
        ),
        boxShadow: [
          BoxShadow(
            color: colors.oakShade.withValues(alpha: 0.35),
            offset: const Offset(0, 2),
            blurRadius: 0,
          ),
        ],
      ),
      child: SafeArea(
        bottom: false,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Row(
            children: [
              IconButton(
                key: const Key('cabinet_back_button'),
                tooltip: 'Quay lại phòng tủ',
                onPressed: onBack,
                icon: Icon(Icons.arrow_back_rounded, color: colors.charcoalInk),
              ),
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(
                    title,
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: ClosetTypography.tabular(textTheme.headlineMedium),
                  ),
                ),
              ),
              IconButton(
                key: const Key('cabinet_view_toggle_button'),
                tooltip: isGridMode ? 'Xem dạng treo' : 'Xem dạng lưới',
                onPressed: onToggleView,
                icon: Icon(
                  isGridMode
                      ? Icons.checkroom_rounded
                      : Icons.grid_view_rounded,
                  color: colors.charcoalInk,
                ),
              ),
              IconButton(
                key: const Key('cabinet_add_button'),
                tooltip: 'Thêm $categoryLabel',
                onPressed: onAdd,
                icon: Icon(Icons.add_rounded, color: colors.charcoalInk),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FullScreenHangerMode extends StatelessWidget {
  const _FullScreenHangerMode({
    super.key,
    required this.spec,
    required this.items,
    required this.activeIndex,
    required this.controller,
    required this.onPageChanged,
    required this.onTapItem,
    required this.onOpenDetail,
    required this.onToggleFavorite,
    required this.onTryOn,
  });

  final AtelierCabinetSpec spec;
  final List<GarmentItem> items;
  final int activeIndex;
  final PageController controller;
  final ValueChanged<int> onPageChanged;
  final void Function(int index, GarmentItem item) onTapItem;
  final ValueChanged<GarmentItem> onOpenDetail;
  final ValueChanged<GarmentItem> onToggleFavorite;
  final ValueChanged<GarmentItem> onTryOn;

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final bottomPadding = MediaQuery.paddingOf(context).bottom;
    final activeItem = items[activeIndex];

    return Column(
      children: [
        Expanded(
          child: Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  colors.oakShade.withValues(alpha: 0.24),
                  colors.oakInterior,
                ],
              ),
            ),
            child: Column(
              children: [
                if (spec.usesHangerRail) ...[
                  const SizedBox(height: 18),
                  Container(
                    height: 8,
                    margin: const EdgeInsets.symmetric(horizontal: 14),
                    decoration: BoxDecoration(
                      color: colors.brushedBrass,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: colors.cabinetInk, width: 1),
                    ),
                  ),
                ] else
                  const SizedBox(height: 16),
                Expanded(
                  child: PageView.builder(
                    key: const Key('cabinet_hanger_pager'),
                    controller: controller,
                    itemCount: items.length,
                    onPageChanged: onPageChanged,
                    itemBuilder: (context, index) {
                      final item = items[index];
                      final isCenter = index == activeIndex;

                      return Semantics(
                        button: true,
                        selected: isCenter,
                        label: isCenter
                            ? 'Xem chi tiết ${item.name}'
                            : 'Chọn ${item.name}',
                        onTap: () => onTapItem(index, item),
                        excludeSemantics: true,
                        child: AnimatedScale(
                          scale: isCenter ? 1.0 : 0.86,
                          alignment: spec.usesHangerRail
                              ? Alignment.topCenter
                              : Alignment.bottomCenter,
                          duration: disableAnimations
                              ? Duration.zero
                              : const Duration(milliseconds: 220),
                          curve: Curves.easeOutCubic,
                          child: InkWell(
                            onTap: () => onTapItem(index, item),
                            borderRadius: BorderRadius.circular(18),
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(6, 0, 6, 16),
                              child: Column(
                                children: [
                                  if (spec.usesHangerRail)
                                    CustomPaint(
                                      size: const Size(124, 34),
                                      painter: _CabinetHangerPainter(
                                        woodColor: colors.honeyOak,
                                        brassColor: colors.brushedBrass,
                                        inkColor: colors.cabinetInk,
                                      ),
                                    ),
                                  Expanded(
                                    child: Container(
                                      width: double.infinity,
                                      padding: const EdgeInsets.all(14),
                                      decoration: BoxDecoration(
                                        color: isCenter
                                            ? colors.canvas
                                            : colors.softStone.withValues(
                                                alpha: 0.82,
                                              ),
                                        borderRadius: BorderRadius.circular(20),
                                        border: Border.all(
                                          color: isCenter
                                              ? colors.terracotta.withValues(
                                                  alpha: 0.8,
                                                )
                                              : colors.hairlineSand,
                                          width: isCenter ? 1.8 : 1,
                                        ),
                                        boxShadow: isCenter
                                            ? [
                                                BoxShadow(
                                                  color: colors.oakShade
                                                      .withValues(alpha: 0.22),
                                                  blurRadius: 16,
                                                  offset: const Offset(0, 6),
                                                ),
                                              ]
                                            : null,
                                      ),
                                      child: GarmentImage(
                                        item: item,
                                        fit: BoxFit.contain,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
        // Bottom wooden shelf lip + active garment info & actions
        Container(
          width: double.infinity,
          decoration: BoxDecoration(
            color: colors.runway,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
            border: Border(
              top: BorderSide(color: colors.oakShade, width: 1.5),
            ),
          ),
          padding: EdgeInsets.fromLTRB(16, 14, 16, bottomPadding + 14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Semantics(
                      button: true,
                      onTap: () => onOpenDetail(activeItem),
                      label:
                          'Xem chi tiết ${activeItem.name}, ${activeItem.wearCount > 0 ? "Mặc ${activeItem.wearCount} lần" : "Món mới"}',
                      excludeSemantics: true,
                      child: InkWell(
                        onTap: () => onOpenDetail(activeItem),
                        borderRadius: BorderRadius.circular(8),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 48),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  activeItem.name,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: textTheme.headlineSmall,
                                ),
                                const SizedBox(height: 4),
                                Row(
                                  children: [
                                    for (final code
                                        in activeItem.colors.take(3))
                                      Container(
                                        width: 10,
                                        height: 10,
                                        margin: const EdgeInsets.only(right: 4),
                                        decoration: BoxDecoration(
                                          color: WardrobeCatalog.colorSwatch(
                                            code,
                                          ),
                                          shape: BoxShape.circle,
                                          border: Border.all(
                                            color: colors.hairlineSand,
                                          ),
                                        ),
                                      ),
                                    const SizedBox(width: 4),
                                    Flexible(
                                      child: Text(
                                        activeItem.wearCount > 0
                                            ? 'Mặc ${activeItem.wearCount} lần'
                                            : 'Món mới',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: ClosetTypography.tabular(
                                          textTheme.bodySmall,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Semantics(
                    label: 'Món ${activeIndex + 1} trên ${items.length}',
                    excludeSemantics: true,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: colors.softStone,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: colors.hairlineSand),
                      ),
                      child: Text(
                        '${activeIndex + 1} / ${items.length}',
                        style: ClosetTypography.tabular(textTheme.labelMedium),
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  IconButton(
                    constraints: const BoxConstraints(
                      minWidth: 48,
                      minHeight: 48,
                    ),
                    tooltip: activeItem.isFavorite
                        ? 'Bỏ yêu thích ${activeItem.name}'
                        : 'Yêu thích ${activeItem.name}',
                    onPressed: () => onToggleFavorite(activeItem),
                    icon: Icon(
                      activeItem.isFavorite
                          ? Icons.favorite_rounded
                          : Icons.favorite_border_rounded,
                      color: activeItem.isFavorite
                          ? colors.deepTerracottaInk
                          : colors.warmUmber,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TactileButton(
                      key: const Key('cabinet_detail_button'),
                      label: 'Chi tiết',
                      icon: const Icon(Icons.tune_rounded),
                      variant: ClosetButtonVariant.secondary,
                      expanded: true,
                      onPressed: () => onOpenDetail(activeItem),
                    ),
                  ),
                  if (TryOnService.isGarmentSupported(activeItem)) ...[
                    const SizedBox(width: 10),
                    Expanded(
                      child: TactileButton(
                        key: const Key('cabinet_tryon_button'),
                        label: 'Thử AI',
                        icon: const Icon(Icons.auto_awesome_outlined),
                        variant: ClosetButtonVariant.aiAccent,
                        expanded: true,
                        onPressed: () => onTryOn(activeItem),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _FullHeightGridMode extends StatelessWidget {
  const _FullHeightGridMode({
    super.key,
    required this.items,
    required this.onTapItem,
    required this.onToggleFavorite,
  });

  final List<GarmentItem> items;
  final ValueChanged<GarmentItem> onTapItem;
  final ValueChanged<GarmentItem> onToggleFavorite;

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;
    final bottomPadding = MediaQuery.paddingOf(context).bottom;
    final scale = MediaQuery.textScalerOf(context).scale(1);

    return Container(
      color: colors.runway,
      child: GridView.builder(
        key: const Key('cabinet_grid_view'),
        padding: EdgeInsets.fromLTRB(14, 16, 14, bottomPadding + 24),
        itemCount: items.length,
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 2,
          mainAxisSpacing: 12,
          crossAxisSpacing: 12,
          childAspectRatio: scale >= 1.3 ? 0.74 : 0.82,
        ),
        itemBuilder: (context, index) {
          final item = items[index];
          return Semantics(
            container: true,
            child: Stack(
              children: [
                Semantics(
                  button: true,
                  onTap: () => onTapItem(item),
                  label: 'Xem chi tiết ${item.name}',
                  excludeSemantics: true,
                  child: Material(
                    key: Key('cabinet_item_${item.id}'),
                    color: colors.softStone,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(18),
                      side: BorderSide(color: colors.hairlineSand),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () => onTapItem(item),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(10, 12, 10, 10),
                        child: Column(
                          children: [
                            Expanded(
                              child: Padding(
                                padding: const EdgeInsets.all(4),
                                child: GarmentImage(
                                  item: item,
                                  fit: BoxFit.contain,
                                ),
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              item.name,
                              maxLines: scale >= 1.3 ? 2 : 1,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                              style: textTheme.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                                color: colors.charcoalInk,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  top: 2,
                  right: 2,
                  child: SizedBox(
                    width: 48,
                    height: 48,
                    child: IconButton(
                      tooltip: item.isFavorite
                          ? 'Bỏ yêu thích ${item.name}'
                          : 'Yêu thích ${item.name}',
                      onPressed: () => onToggleFavorite(item),
                      icon: Icon(
                        item.isFavorite
                            ? Icons.favorite_rounded
                            : Icons.favorite_border_rounded,
                        size: 20,
                        color: item.isFavorite
                            ? colors.deepTerracottaInk
                            : colors.warmUmber,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _CabinetHangerPainter extends CustomPainter {
  const _CabinetHangerPainter({
    required this.woodColor,
    required this.brassColor,
    required this.inkColor,
  });

  final Color woodColor;
  final Color brassColor;
  final Color inkColor;

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final hookPaint = Paint()
      ..color = brassColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.round;

    canvas.drawArc(
      Rect.fromCenter(center: Offset(cx, 5), width: 10, height: 10),
      math.pi,
      math.pi * 1.25,
      false,
      hookPaint,
    );
    canvas.drawLine(Offset(cx, 9), Offset(cx, 18), hookPaint);

    // Wooden hanger shoulders resting flush on top of the garment card (y = size.height)
    final span = math.min(size.width * 0.44, 52.0);
    final shoulderPath = Path()
      ..moveTo(cx, 17)
      ..lineTo(cx - span, size.height)
      ..lineTo(cx + span, size.height)
      ..close();
    canvas.drawPath(shoulderPath, Paint()..color = woodColor);
    canvas.drawPath(
      shoulderPath,
      Paint()
        ..color = inkColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_CabinetHangerPainter oldDelegate) => false;
}

class _EmptyCabinetInterior extends StatelessWidget {
  const _EmptyCabinetInterior({
    required this.spec,
    required this.colors,
    required this.textTheme,
    required this.onAdd,
  });

  final AtelierCabinetSpec spec;
  final ClosetColors colors;
  final TextTheme textTheme;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: 72,
            height: 72,
            decoration: BoxDecoration(
              color: colors.canvas.withValues(alpha: 0.75),
              shape: BoxShape.circle,
              border: Border.all(color: colors.hairlineSand),
            ),
            child: Center(
              child: AtelierCategoryGlyph(
                category: spec.category,
                color: colors.warmUmber,
                size: 32,
              ),
            ),
          ),
          const SizedBox(height: 16),
          Semantics(
            header: true,
            child: Text(
              'Khoang ${spec.label} chưa có món nào',
              style: textTheme.headlineMedium,
              textAlign: TextAlign.center,
            ),
          ),
          const SizedBox(height: 16),
          TactileButton(
            key: const Key('cabinet_empty_add_button'),
            label: 'Thêm ${spec.label}',
            icon: const Icon(Icons.add_rounded),
            variant: ClosetButtonVariant.primary,
            onPressed: onAdd,
          ),
        ],
      ),
    );
  }
}
