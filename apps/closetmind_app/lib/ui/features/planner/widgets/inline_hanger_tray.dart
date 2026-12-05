import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../../domain/models/garment_item.dart';
import '../../../../domain/models/wardrobe_catalog.dart';
import '../../../core/theme/closet_colors.dart';
import '../../closet/widgets/atelier_cabinet_catalog.dart';
import '../../closet/widgets/garment_card.dart';
import '../view_models/planner_view_model.dart';

/// Khay móc treo gỗ/đồng trượt từ đáy màn hình khi chạm vào món để đổi/thêm 1 chạm.
class InlineHangerTray extends StatelessWidget {
  const InlineHangerTray({super.key, required this.vm});

  final PlannerViewModel vm;

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    final isAdding = vm.isAddingGarment;
    final editingId = vm.editingGarmentId;
    final editingItem = editingId != null ? vm.itemsById[editingId] : null;
    final activeCategory = isAdding
        ? vm.addingCategory!
        : (editingItem?.category ?? 'top');

    final candidates = isAdding
        ? vm.addCandidatesFor(activeCategory)
        : (editingId != null ? vm.swapCandidatesFor(editingId) : const <GarmentItem>[]);

    final title = isAdding
        ? 'Thêm ${WardrobeCatalog.categoryLabel(activeCategory)}'
        : 'Đổi ${WardrobeCatalog.categoryLabel(activeCategory)}';

    return Material(
      key: const Key('inline_hanger_tray'),
      color: colors.canvas,
      shape: RoundedRectangleBorder(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        side: BorderSide(color: colors.cabinetInk, width: 1.2),
      ),
      elevation: 10,
      shadowColor: colors.cabinetInk.withValues(alpha: 0.25),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: EdgeInsets.only(bottom: bottomInset + 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 8),
            Container(
              width: 38,
              height: 4,
              decoration: BoxDecoration(
                color: colors.hairlineSand,
                borderRadius: BorderRadius.circular(999),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 4, 12, 4),
              child: Row(
                children: [
                  TextButton(
                    key: const Key('inline_edit_cancel_button'),
                    style: TextButton.styleFrom(
                      minimumSize: const Size(48, 48),
                      foregroundColor: colors.warmUmber,
                    ),
                    onPressed: vm.cancelInlineEdit,
                    child: const Text('Hủy'),
                  ),
                  Expanded(
                    child: Text(
                      title,
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.titleMedium,
                    ),
                  ),
                  Semantics(
                    button: true,
                    enabled: !vm.isBusy,
                    label: 'Xong chỉnh sửa bộ phối',
                    child: Material(
                      key: const Key('inline_edit_done_button'),
                      color: colors.deepTerracottaInk,
                      shape: const StadiumBorder(),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: vm.isBusy ? null : () => vm.finishInlineEdit(),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(
                            minWidth: 68,
                            minHeight: 48,
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 18),
                            child: Center(
                              child: Text(
                                'Xong',
                                style: textTheme.labelLarge?.copyWith(
                                  color: colors.canvas,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (isAdding) ...[
              SizedBox(
                height: 52,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  itemCount: PlannerViewModel.addCategoryOrder.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 8),
                  itemBuilder: (context, index) {
                    final cat = PlannerViewModel.addCategoryOrder[index];
                    final selected = cat == activeCategory;
                    final label = WardrobeCatalog.categoryLabel(cat);
                    return Semantics(
                      button: true,
                      selected: selected,
                      label: label,
                      child: Tooltip(
                        message: label,
                        excludeFromSemantics: true,
                        child: Material(
                          key: Key('inline_add_cat_$cat'),
                          color: selected
                              ? colors.espressoBlack
                              : colors.warmPebble,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: InkWell(
                            onTap: () => vm.selectAddCategory(cat),
                            child: SizedBox(
                              width: 48,
                              height: 48,
                              child: Center(
                                child: AtelierCategoryGlyph(
                                  category: cat,
                                  color: selected
                                      ? colors.canvas
                                      : colors.charcoalInk,
                                  size: 20,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 8),
            ],
            // Thanh móc treo đồng thau Atelier
            Container(
              height: 6,
              margin: const EdgeInsets.symmetric(horizontal: 16),
              decoration: BoxDecoration(
                color: colors.brushedBrass,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: colors.cabinetInk, width: 1),
              ),
            ),
            SizedBox(
              height: 118,
              child: candidates.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Flexible(
                              child: Text(
                                'Chưa có ${WardrobeCatalog.categoryLabel(activeCategory).toLowerCase()} khác trong tủ',
                                style: textTheme.bodySmall,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            const SizedBox(width: 8),
                            TextButton(
                              key: const Key('inline_add_new_garment_button'),
                              style: TextButton.styleFrom(
                                minimumSize: const Size(48, 48),
                                foregroundColor: colors.deepTerracottaInk,
                              ),
                              onPressed: () => context.push(
                                '/closet/add?category=$activeCategory',
                              ),
                              child: const Text('+ Thêm món'),
                            ),
                          ],
                        ),
                      ),
                    )
                  : ListView.separated(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                      itemCount: candidates.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 10),
                      itemBuilder: (context, index) {
                        final item = candidates[index];
                        final selected = !isAdding && item.id == editingId;
                        final usesHanger =
                            AtelierCabinetCatalog.specFor(item.category)
                                .usesHangerRail;
                        return _HangerCandidateCard(
                          item: item,
                          selected: selected,
                          usesHanger: usesHanger,
                          onTap: () {
                            if (isAdding) {
                              vm.addGarmentToSelectedDay(item.id);
                            } else if (editingId != null) {
                              vm.replaceGarmentInSelectedDay(editingId, item.id);
                            }
                          },
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HangerCandidateCard extends StatelessWidget {
  const _HangerCandidateCard({
    required this.item,
    required this.selected,
    required this.usesHanger,
    required this.onTap,
  });

  final GarmentItem item;
  final bool selected;
  final bool usesHanger;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    return Semantics(
      button: true,
      selected: selected,
      label: '${item.name}${selected ? ', đang chọn' : ''}',
      excludeSemantics: true,
      child: Tooltip(
        message: item.name,
        child: InkWell(
          key: Key('hanger_candidate_${item.id}'),
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: SizedBox(
            width: 86,
            child: Column(
              children: [
                SizedBox(
                  height: 14,
                  child: usesHanger
                      ? CustomPaint(
                          size: const Size(34, 14),
                          painter: _MiniHangerPainter(
                            hookColor: colors.cabinetInk,
                            woodColor: colors.honeyOak,
                          ),
                        )
                      : null,
                ),
                Expanded(
                  child: Container(
                    width: 86,
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: selected ? colors.terracottaWash : colors.oakInterior,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: selected ? colors.terracotta : colors.hairlineSand,
                        width: selected ? 2 : 1,
                      ),
                    ),
                    child: GarmentImage(item: item),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MiniHangerPainter extends CustomPainter {
  const _MiniHangerPainter({
    required this.hookColor,
    required this.woodColor,
  });

  final Color hookColor;
  final Color woodColor;

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final ink = Paint()
      ..color = hookColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round;

    // Hook
    canvas.drawArc(
      Rect.fromCenter(center: Offset(cx, 3.5), width: 6, height: 6),
      3.14,
      3.14,
      false,
    ink);
    canvas.drawLine(Offset(cx, 6), Offset(cx, 9), ink);

    // Wooden shoulder
    final shoulder = Path()
      ..moveTo(cx, 9)
      ..lineTo(3, size.height)
      ..lineTo(size.width - 3, size.height)
      ..close();
    canvas.drawPath(shoulder, Paint()..color = woodColor);
    canvas.drawPath(shoulder, ink);
  }

  @override
  bool shouldRepaint(_MiniHangerPainter oldDelegate) =>
      oldDelegate.hookColor != hookColor || oldDelegate.woodColor != woodColor;
}
