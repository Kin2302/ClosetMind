import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../../domain/models/planner_models.dart';
import '../../../../domain/models/travel_packing_models.dart';
import '../../../core/theme/atelier_motion.dart';
import '../../../core/theme/closet_colors.dart';
import '../../../core/theme/closet_typography.dart';
import '../../../core/widgets/atelier_illustration_slot.dart';
import '../../../core/widgets/tactile_button.dart';
import '../view_models/planner_view_model.dart';
import 'fashion_ai_feedback.dart';
import 'travel_days_tab.dart';
import 'travel_guide_tab.dart';
import 'travel_packing_list_tab.dart';

class TravelPackSection extends StatefulWidget {
  const TravelPackSection({
    super.key,
    required this.vm,
    required this.isOpeningRoom,
    required this.onOpenConfig,
    required this.onOpenRationale,
    required this.onTryOn,
    required this.onOpenRoom,
  });

  final PlannerViewModel vm;
  final bool isOpeningRoom;
  final VoidCallback onOpenConfig;
  final ValueChanged<WeeklyDayPlan> onOpenRationale;
  final ValueChanged<List<String>> onTryOn;
  final VoidCallback onOpenRoom;

  @override
  State<TravelPackSection> createState() => _TravelPackSectionState();
}

class _TravelPackSectionState extends State<TravelPackSection> {
  int _activeTab = 0; // 0: Cẩm nang, 1: Lịch ngày, 2: Xếp đồ
  bool _agentTraceExpanded = false;

  static const _weekdayNames = [
    'Thứ Hai',
    'Thứ Ba',
    'Thứ Tư',
    'Thứ Năm',
    'Thứ Sáu',
    'Thứ Bảy',
    'Chủ nhật',
  ];
  static const _weekdayShort = ['T2', 'T3', 'T4', 'T5', 'T6', 'T7', 'CN'];

  Future<void> _confirmDeleteTrip() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: const Text('Xóa vali chuyến đi này?'),
        content: const Text(
          'Kế hoạch và bảng tích đồ sẽ bị xóa khỏi cả điện thoại lẫn bản Web.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(false),
            child: const Text('Giữ lại'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(true),
            child: Text(
              'Xóa vali',
              style: TextStyle(color: context.closetColors.crimson),
            ),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await widget.vm.deleteTravelPlan();
    }
  }

  @override
  Widget build(BuildContext context) {
    final vm = widget.vm;
    if (vm.isGeneratingTravel) {
      return const _TravelGeneratingStage();
    }
    final plan = vm.travelPlan;
    if (plan == null) {
      return _TravelEmptyStage(onOpenConfig: widget.onOpenConfig);
    }

    final packedCount = plan.packedItemIds.length;
    final checkedCount = plan.checkedItemIds
        .where(plan.packedItemIds.contains)
        .length;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _TravelPostcardCard(
          plan: plan,
          checkedCount: checkedCount,
          packedCount: packedCount,
          isOpeningRoom: widget.isOpeningRoom,
          isBusy: vm.isBusy,
          onOpenRoom: widget.onOpenRoom,
          onOpenConfig: widget.onOpenConfig,
          onDelete: _confirmDeleteTrip,
        ),
        const SizedBox(height: 12),
        if (vm.travelUnderstood.isNotEmpty && !vm.isInlineEditing) ...[
          AiUnderstoodBar(items: vm.travelUnderstood),
          const SizedBox(height: 12),
        ],
        _TravelSegmentBar(
          activeTab: _activeTab,
          checkedCount: checkedCount,
          packedCount: packedCount,
          onSelect: (tab) {
            if (_activeTab != tab) AtelierHaptics.selection();
            setState(() => _activeTab = tab);
          },
        ),
        const SizedBox(height: 14),
        AnimatedSwitcher(
          duration: disableAnimations
              ? Duration.zero
              : const Duration(milliseconds: 200),
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeInCubic,
          child: switch (_activeTab) {
            0 => TravelGuideTab(
                key: const ValueKey('travel_guide_content'),
                plan: plan,
                agentTraceExpanded: _agentTraceExpanded,
                onToggleAgentTrace: () => setState(
                  () => _agentTraceExpanded = !_agentTraceExpanded,
                ),
              ),
            1 => TravelDaysTab(
                key: const ValueKey('travel_days_content'),
                vm: vm,
                plan: plan,
                weekdayNames: _weekdayNames,
                weekdayShort: _weekdayShort,
                onOpenRationale: widget.onOpenRationale,
                onTryOn: widget.onTryOn,
              ),
            _ => TravelPackingListTab(
                key: const ValueKey('travel_packing_content'),
                vm: vm,
                plan: plan,
              ),
          },
        ),
        if (vm.travelMissingItems.isNotEmpty && !vm.isInlineEditing) ...[
          const SizedBox(height: 14),
          MissingItemsCard(
            items: vm.travelMissingItems,
            onAddMissingItem: (category) =>
                GoRouter.maybeOf(context)?.push('/closet/add?category=$category'),
          ),
        ],
      ],
    );
  }
}

class _TravelEmptyStage extends StatelessWidget {
  const _TravelEmptyStage({required this.onOpenConfig});

  final VoidCallback onOpenConfig;

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: colors.canvas,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: colors.hairlineSand),
      ),
      child: Column(
        children: [
          const AtelierIllustrationSlot(
            scene: AtelierScene.weeklyLoading,
            size: 148,
            animate: false,
          ),
          const SizedBox(height: 12),
          Semantics(
            header: true,
            child: Text(
              'Chưa có vali du lịch',
              style: textTheme.headlineMedium,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Nhập điểm đến bất kỳ để AI tra cứu thời tiết, văn hóa mặc và gom đồ gọn nhẹ đồng bộ tức thì với bản Web.',
            style: textTheme.bodySmall,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 16),
          TactileButton(
            key: const Key('empty_open_travel_config_button'),
            label: 'Xếp vali chuyến đi',
            icon: const Icon(Icons.luggage_outlined),
            expanded: true,
            onPressed: onOpenConfig,
          ),
        ],
      ),
    );
  }
}

class _TravelGeneratingStage extends StatelessWidget {
  const _TravelGeneratingStage();

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;
    return Semantics(
      key: const Key('travel_loading_stage'),
      container: true,
      liveRegion: true,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
        decoration: BoxDecoration(
          color: colors.canvas,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: colors.hairlineSand),
        ),
        child: Column(
          children: [
            const AtelierIllustrationSlot(
              scene: AtelierScene.weeklyLoading,
              size: 196,
            ),
            const SizedBox(height: 16),
            Text(
              'Trợ lý AI đang tìm hiểu điểm đến & xếp vali...',
              style: textTheme.headlineMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 6),
            Text(
              'Đang tra cứu thời tiết thực tế và chọn đồ phối xoay vòng ít cồng kềnh nhất.',
              style: textTheme.bodySmall,
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}

class _TravelPostcardCard extends StatelessWidget {
  const _TravelPostcardCard({
    required this.plan,
    required this.checkedCount,
    required this.packedCount,
    required this.isOpeningRoom,
    required this.isBusy,
    required this.onOpenRoom,
    required this.onOpenConfig,
    required this.onDelete,
  });

  final TravelPackingPlan plan;
  final int checkedCount;
  final int packedCount;
  final bool isOpeningRoom;
  final bool isBusy;
  final VoidCallback onOpenRoom;
  final VoidCallback onOpenConfig;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;
    final progress = packedCount == 0
        ? 0.0
        : (checkedCount / packedCount).clamp(0.0, 1.0);
    final allPacked = packedCount > 0 && checkedCount == packedCount;

    return Container(
      key: const Key('travel_postcard_card'),
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.canvas,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: colors.oakShade.withValues(alpha: 0.7)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'BƯU THIẾP HÀNH LÝ · ${plan.days.length} NGÀY',
                      style: textTheme.labelSmall?.copyWith(
                        letterSpacing: 1.1,
                        color: colors.deepTerracottaInk,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Semantics(
                      header: true,
                      child: Text(
                        plan.country != null && plan.country!.isNotEmpty
                            ? '${plan.destination}, ${plan.country}'
                            : plan.destination,
                        style: textTheme.headlineMedium,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                key: const Key('travel_reconfig_button'),
                tooltip: 'Đổi chuyến đi',
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                onPressed: isBusy ? null : onOpenConfig,
                icon: const Icon(Icons.edit_outlined, size: 20),
              ),
              IconButton(
                key: const Key('travel_delete_button'),
                tooltip: 'Xóa vali',
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                onPressed: isBusy ? null : onDelete,
                icon: Icon(
                  Icons.delete_outline_rounded,
                  size: 20,
                  color: colors.crimson,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              if (plan.usedLiveSearch)
                TravelInfoPill(
                  icon: Icons.public_rounded,
                  label: 'Tìm hiểu thực tế',
                  bg: colors.softStone,
                  fg: colors.charcoalInk,
                ),
              if (plan.savedItemCount > 0)
                TravelInfoPill(
                  icon: Icons.auto_awesome_outlined,
                  label: 'Tiết kiệm ${plan.savedItemCount} món',
                  bg: colors.terracottaWash,
                  fg: colors.deepTerracottaInk,
                ),
              if (allPacked)
                TravelInfoPill(
                  icon: Icons.check_circle_outline_rounded,
                  label: 'Vali đã đủ đồ!',
                  bg: colors.deepSage.withValues(alpha: 0.14),
                  fg: colors.deepSage,
                ),
            ],
          ),
          const SizedBox(height: 12),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ExcludeSemantics(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: TweenAnimationBuilder<double>(
                    tween: Tween<double>(end: progress),
                    duration: MediaQuery.disableAnimationsOf(context)
                        ? Duration.zero
                        : AtelierMotion.medium,
                    curve: AtelierMotion.easeOut,
                    builder: (context, animatedValue, _) {
                      return LinearProgressIndicator(
                        value: animatedValue,
                        minHeight: 8,
                        backgroundColor: colors.softStone,
                        valueColor: AlwaysStoppedAnimation<Color>(
                          allPacked
                              ? colors.deepSage
                              : colors.deepTerracottaInk,
                        ),
                      );
                    },
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '$checkedCount/$packedCount món đã bỏ vào vali',
                style: ClosetTypography.tabular(textTheme.labelMedium),
              ),
            ],
          ),
          const SizedBox(height: 14),
          TactileButton(
            key: const Key('travel_open_room_button'),
            label: 'Phòng phối đồ chung',
            icon: const Icon(Icons.groups_outlined),
            variant: ClosetButtonVariant.secondary,
            expanded: true,
            isLoading: isOpeningRoom,
            onPressed: isBusy || isOpeningRoom ? null : onOpenRoom,
          ),
        ],
      ),
    );
  }
}

class _TravelSegmentBar extends StatelessWidget {
  const _TravelSegmentBar({
    required this.activeTab,
    required this.checkedCount,
    required this.packedCount,
    required this.onSelect,
  });

  final int activeTab;
  final int checkedCount;
  final int packedCount;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: colors.warmPebble,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: colors.hairlineSand),
      ),
      child: Row(
        children: [
          _SegmentItem(
            key: const Key('travel_tab_guide'),
            label: 'Cẩm nang',
            selected: activeTab == 0,
            onTap: () => onSelect(0),
          ),
          _SegmentItem(
            key: const Key('travel_tab_days'),
            label: 'Lịch ngày',
            selected: activeTab == 1,
            onTap: () => onSelect(1),
          ),
          _SegmentItem(
            key: const Key('travel_tab_packing'),
            label: 'Xếp đồ ($checkedCount/$packedCount)',
            selected: activeTab == 2,
            onTap: () => onSelect(2),
          ),
        ],
      ),
    );
  }
}

class _SegmentItem extends StatelessWidget {
  const _SegmentItem({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;
    return Expanded(
      child: Semantics(
        button: true,
        selected: selected,
        label: label,
        child: Material(
          color: selected ? colors.espressoBlack : Colors.transparent,
          borderRadius: BorderRadius.circular(999),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: ExcludeSemantics(
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 6,
                    ),
                    child: Text(
                      label,
                      maxLines: 2,
                      textAlign: TextAlign.center,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.labelMedium?.copyWith(
                        color: selected ? colors.canvas : colors.charcoalInk,
                        fontWeight: selected
                            ? FontWeight.w700
                            : FontWeight.w500,
                      ),
                    ),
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
