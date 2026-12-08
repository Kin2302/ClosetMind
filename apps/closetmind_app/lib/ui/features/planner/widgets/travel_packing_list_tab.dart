import 'package:flutter/material.dart';

import '../../../../domain/models/travel_packing_models.dart';
import '../../../../domain/models/wardrobe_catalog.dart';
import '../../../core/theme/atelier_motion.dart';
import '../../../core/theme/closet_colors.dart';
import '../../closet/widgets/garment_card.dart';
import '../view_models/planner_view_model.dart';

class TravelPackingListTab extends StatelessWidget {
  const TravelPackingListTab({
    super.key,
    required this.vm,
    required this.plan,
  });

  final PlannerViewModel vm;
  final TravelPackingPlan plan;

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;
    final stats = recomputePackingStats(
      days: plan.days,
      checkedItemIds: plan.checkedItemIds,
      itemsById: vm.itemsById,
    );
    final checkedSet = plan.checkedItemIds.toSet();

    if (plan.packedItemIds.isEmpty) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: colors.softStone,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Text(
          'Chưa có món đồ nào trong danh sách xếp vali.',
          style: textTheme.bodyMedium,
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Chạm để tích món đã bỏ vào vali (tự đồng bộ tức thì với Web):',
          style: textTheme.bodySmall,
        ),
        const SizedBox(height: 10),
        for (final itemId in plan.packedItemIds) ...[
          _PackingChecklistRow(
            itemId: itemId,
            vm: vm,
            checked: checkedSet.contains(itemId),
            wearDays: stats.wearDaysById[itemId] ?? 1,
            onToggle: () {
              final wasChecked = checkedSet.contains(itemId);
              final willCompleteAll =
                  !wasChecked &&
                  plan.packedItemIds.isNotEmpty &&
                  (checkedSet.length + 1) >= plan.packedItemIds.length;
              if (willCompleteAll) {
                AtelierHaptics.medium();
              } else {
                AtelierHaptics.selection();
              }
              vm.toggleTravelCheckedItem(itemId);
            },
          ),
          const SizedBox(height: 8),
        ],
      ],
    );
  }
}

class _PackingChecklistRow extends StatelessWidget {
  const _PackingChecklistRow({
    required this.itemId,
    required this.vm,
    required this.checked,
    required this.wearDays,
    required this.onToggle,
  });

  final String itemId;
  final PlannerViewModel vm;
  final bool checked;
  final int wearDays;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;
    final item = vm.itemsById[itemId];

    return Semantics(
      button: true,
      checked: checked,
      label: item?.name ?? 'Món đồ #$itemId',
      child: Material(
        key: Key('packing_item_$itemId'),
        color: checked
            ? colors.deepSage.withValues(alpha: 0.08)
            : colors.canvas,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(
            color: checked ? colors.deepSage : colors.hairlineSand,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onToggle,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 60),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: Container(
                      width: 46,
                      height: 46,
                      color: colors.softStone,
                      child: item != null
                          ? GarmentImage(item: item, cacheWidth: 160)
                          : Icon(
                              Icons.checkroom_outlined,
                              color: colors.warmUmber,
                            ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item?.name ?? 'Món đồ đã xóa khỏi tủ',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: textTheme.titleSmall?.copyWith(
                            decoration: checked
                                ? TextDecoration.lineThrough
                                : null,
                            color: checked
                                ? colors.warmUmber
                                : colors.charcoalInk,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${item != null ? WardrobeCatalog.categoryLabel(item.category) : 'Trang phục'} · Mặc $wearDays ngày',
                          style: textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Icon(
                    checked
                        ? Icons.check_box_rounded
                        : Icons.check_box_outline_blank_rounded,
                    color: checked ? colors.deepSage : colors.warmUmber,
                    size: 24,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
