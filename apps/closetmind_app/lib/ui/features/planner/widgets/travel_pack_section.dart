import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../domain/models/planner_models.dart';
import '../../../../domain/models/travel_packing_models.dart';
import '../../../../domain/models/wardrobe_catalog.dart';
import '../../../core/theme/atelier_motion.dart';
import '../../../core/theme/closet_colors.dart';
import '../../../core/theme/closet_typography.dart';
import '../../../core/widgets/atelier_illustration_slot.dart';
import '../../../core/widgets/tactile_button.dart';
import '../../closet/widgets/garment_card.dart';
import '../view_models/planner_view_model.dart';
import 'outfit_editorial_card.dart';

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
            0 => _TravelGuideTab(
                key: const ValueKey('travel_guide_content'),
                plan: plan,
                agentTraceExpanded: _agentTraceExpanded,
                onToggleAgentTrace: () => setState(
                  () => _agentTraceExpanded = !_agentTraceExpanded,
                ),
              ),
            1 => _TravelDaysTab(
                key: const ValueKey('travel_days_content'),
                vm: vm,
                plan: plan,
                weekdayNames: _weekdayNames,
                weekdayShort: _weekdayShort,
                onOpenRationale: widget.onOpenRationale,
                onTryOn: widget.onTryOn,
              ),
            _ => _TravelPackingListTab(
                key: const ValueKey('travel_packing_content'),
                vm: vm,
                plan: plan,
              ),
          },
        ),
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
                    Text(
                      plan.country != null && plan.country!.isNotEmpty
                          ? '${plan.destination}, ${plan.country}'
                          : plan.destination,
                      style: textTheme.headlineMedium,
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
                _InfoPill(
                  icon: Icons.public_rounded,
                  label: 'Tìm hiểu thực tế',
                  bg: colors.softStone,
                  fg: colors.charcoalInk,
                ),
              if (plan.savedItemCount > 0)
                _InfoPill(
                  icon: Icons.auto_awesome_outlined,
                  label: 'Tiết kiệm ${plan.savedItemCount} món',
                  bg: colors.terracottaWash,
                  fg: colors.deepTerracottaInk,
                ),
              if (allPacked)
                _InfoPill(
                  icon: Icons.check_circle_outline_rounded,
                  label: 'Vali đã đủ đồ!',
                  bg: colors.deepSage.withValues(alpha: 0.14),
                  fg: colors.deepSage,
                ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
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
              const SizedBox(width: 10),
              Text(
                '$checkedCount/$packedCount món đã bỏ vào vali',
                style: ClosetTypography.tabular(textTheme.labelMedium),
              ),
            ],
          ),
          const SizedBox(height: 14),
          TactileButton(
            key: const Key('travel_open_room_button'),
            label: 'Mời bạn duyệt đồ',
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
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    child: Text(
                      label,
                      maxLines: 1,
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

class _TravelGuideTab extends StatelessWidget {
  const _TravelGuideTab({
    super.key,
    required this.plan,
    required this.agentTraceExpanded,
    required this.onToggleAgentTrace,
  });

  final TravelPackingPlan plan;
  final bool agentTraceExpanded;
  final VoidCallback onToggleAgentTrace;

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (plan.vibeSummary.isNotEmpty) ...[
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: colors.canvas,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: colors.hairlineSand),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Tổng quan điểm đến', style: textTheme.titleSmall),
                const SizedBox(height: 6),
                Text(plan.vibeSummary, style: textTheme.bodyMedium),
              ],
            ),
          ),
          const SizedBox(height: 10),
        ],
        if (plan.dressEtiquette != null && plan.dressEtiquette!.isNotEmpty) ...[
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: colors.terracottaWash,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: colors.terracotta.withValues(alpha: 0.45),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Lưu ý trang phục & văn hóa',
                  style: textTheme.titleSmall?.copyWith(
                    color: colors.deepTerracottaInk,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  plan.dressEtiquette!,
                  style: textTheme.bodyMedium?.copyWith(
                    color: colors.charcoalInk,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
        ],
        if (plan.concepts.isNotEmpty ||
            (plan.userNeeds != null && plan.userNeeds!.isNotEmpty)) ...[
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final concept in plan.concepts)
                _InfoPill(
                  icon: Icons.style_outlined,
                  label: concept,
                  bg: colors.warmPebble,
                  fg: colors.charcoalInk,
                ),
              if (plan.userNeeds != null && plan.userNeeds!.isNotEmpty)
                _InfoPill(
                  icon: Icons.notes_rounded,
                  label: plan.userNeeds!,
                  bg: colors.softStone,
                  fg: colors.warmUmber,
                ),
            ],
          ),
          const SizedBox(height: 10),
        ],
        if (plan.packingTips.isNotEmpty) ...[
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: colors.canvas,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: colors.hairlineSand),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Mẹo xếp đồ gọn nhẹ', style: textTheme.titleSmall),
                const SizedBox(height: 8),
                for (final tip in plan.packingTips)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '• ',
                          style: textTheme.bodyMedium?.copyWith(
                            color: colors.deepTerracottaInk,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Expanded(child: Text(tip, style: textTheme.bodyMedium)),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 10),
        ],
        if (plan.sources.isNotEmpty) ...[
          Text('Nguồn tham khảo', style: textTheme.labelLarge),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final src in plan.sources)
                ActionChip(
                  avatar: const Icon(Icons.link_rounded, size: 16),
                  label: Text(src.title),
                  onPressed: () async {
                    await Clipboard.setData(ClipboardData(text: src.url));
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context)
                      ..hideCurrentSnackBar()
                      ..showSnackBar(
                        SnackBar(content: Text('Đã sao chép link: ${src.title}')),
                      );
                  },
                ),
            ],
          ),
          const SizedBox(height: 10),
        ],
        if (plan.agentSteps.isNotEmpty)
          Container(
            decoration: BoxDecoration(
              color: colors.softStone.withValues(alpha: 0.7),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: colors.hairlineSand),
            ),
            child: Column(
              children: [
                InkWell(
                  key: const Key('travel_agent_trace_toggle'),
                  borderRadius: BorderRadius.circular(14),
                  onTap: onToggleAgentTrace,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.memory_rounded,
                          size: 18,
                          color: colors.warmUmber,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Xem quy trình AI xử lý (${plan.agentSteps.length} bước)',
                            style: textTheme.bodySmall?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        Icon(
                          agentTraceExpanded
                              ? Icons.expand_less_rounded
                              : Icons.expand_more_rounded,
                          color: colors.warmUmber,
                        ),
                      ],
                    ),
                  ),
                ),
                if (agentTraceExpanded) ...[
                  Divider(height: 1, color: colors.hairlineSand),
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      children: [
                        for (final step in plan.agentSteps)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Icon(
                                  step.status == 'ok'
                                      ? Icons.check_circle_outline_rounded
                                      : Icons.info_outline_rounded,
                                  size: 16,
                                  color: step.status == 'ok'
                                      ? colors.deepSage
                                      : colors.warmUmber,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        '${step.titleVi} (${step.latencyMs}ms)',
                                        style: textTheme.labelMedium,
                                      ),
                                      if (step.summaryVi.isNotEmpty)
                                        Text(
                                          step.summaryVi,
                                          style: textTheme.bodySmall,
                                        ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
      ],
    );
  }
}

class _TravelDaysTab extends StatefulWidget {
  const _TravelDaysTab({
    super.key,
    required this.vm,
    required this.plan,
    required this.weekdayNames,
    required this.weekdayShort,
    required this.onOpenRationale,
    required this.onTryOn,
  });

  final PlannerViewModel vm;
  final TravelPackingPlan plan;
  final List<String> weekdayNames;
  final List<String> weekdayShort;
  final ValueChanged<WeeklyDayPlan> onOpenRationale;
  final ValueChanged<List<String>> onTryOn;

  @override
  State<_TravelDaysTab> createState() => _TravelDaysTabState();
}

class _TravelDaysTabState extends State<_TravelDaysTab> {
  int _lastIndex = 0;
  double _slideDirection = 1.0;

  @override
  void didUpdateWidget(covariant _TravelDaysTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    final nextIndex = widget.vm.selectedTravelDay;
    if (nextIndex != _lastIndex) {
      _slideDirection = nextIndex > _lastIndex ? 1.0 : -1.0;
      _lastIndex = nextIndex;
    }
  }

  @override
  Widget build(BuildContext context) {
    final vm = widget.vm;
    final plan = widget.plan;
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final index = vm.selectedTravelDay.clamp(0, plan.days.length - 1);
    final day = plan.days[index];
    final look = day.pruned(vm.validItemIds)?.look;
    final date = day.dateTime;
    final isSwapping = vm.swappingTravelIndex == index;

    final removableIds = look == null
        ? const <String>{}
        : {
            for (final id in look.itemIds)
              if (vm.canRemoveGarmentFromSelectedDay(id)) id,
          };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (var i = 0; i < plan.days.length; i++) ...[
                if (i > 0) const SizedBox(width: 8),
                _TravelDayPill(
                  day: plan.days[i],
                  dayIndex: i,
                  selected: i == index,
                  weekdayShort: widget.weekdayShort,
                  onTap: () {
                    if (i != index) AtelierHaptics.selection();
                    vm.selectTravelDay(i);
                  },
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        AnimatedSwitcher(
          duration: disableAnimations ? Duration.zero : AtelierMotion.fast,
          switchInCurve: AtelierMotion.easeOut,
          switchOutCurve: AtelierMotion.easeIn,
          transitionBuilder: (child, animation) {
            if (disableAnimations) return child;
            return FadeTransition(
              opacity: animation,
              child: SlideTransition(
                position: Tween<Offset>(
                  begin: Offset(0.06 * _slideDirection, 0),
                  end: Offset.zero,
                ).animate(animation),
                child: child,
              ),
            );
          },
          child: Column(
            key: ValueKey('travel_${index}_${day.date}'),
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: Text(
                        date == null
                            ? 'Ngày ${index + 1}'
                            : '${widget.weekdayNames[date.weekday - 1]}, ${date.day}/${date.month} · ${WardrobeCatalog.occasionLabel(day.occasion)}',
                        style: textTheme.headlineMedium,
                      ),
                    ),
                  ),
                  if (day.weather != null)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          weatherIcon(day.weather!.conditionCode),
                          size: 16,
                          color: colors.warmUmber,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          day.weather!.rangeText,
                          style: ClosetTypography.tabular(textTheme.bodySmall),
                        ),
                      ],
                    ),
                ],
              ),
              if (day.note != null && day.note!.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    'Lịch trình: ${day.note}',
                    style: textTheme.bodySmall,
                  ),
                ),
              const SizedBox(height: 10),
              if (isSwapping)
                const LinearProgressIndicator(
                  minHeight: 3,
                  semanticsLabel: 'Đang đổi bộ đồ du lịch',
                ),
              if (look == null)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: colors.softStone,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Text(
                    'Bộ này có món đã bị xóa khỏi tủ. Hãy xếp lại vali mới.',
                    style: textTheme.bodyMedium,
                  ),
                )
              else ...[
                OutfitEditorialCard(
                  look: look,
                  itemsById: vm.itemsById,
                  hasAdjacentRepeat: day.hasAdjacentRepeat,
                  interactive: true,
                  showInlineRationale: false,
                  isManuallyEdited: day.isManuallyEdited,
                  selectedGarmentId: vm.editingGarmentId,
                  removableGarmentIds: removableIds,
                  onTapGarment: vm.startEditingGarment,
                  onRemoveGarment: vm.removeGarmentFromSelectedDay,
                  onOpenRationale: () => widget.onOpenRationale(day),
                  onTapAddGarment: () => vm.startAddingGarment(),
                ),
                if (!vm.isInlineEditing) ...[
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      TactileButton(
                        key: const Key('travel_swap_day_button'),
                        label: 'Đổi AI',
                        icon: const Icon(Icons.swap_horiz_rounded),
                        variant: ClosetButtonVariant.aiAccent,
                        isLoading: isSwapping,
                        onPressed:
                            vm.isBusy ? null : () => vm.swapTravelDay(index),
                      ),
                      TactileButton(
                        key: const Key('travel_try_on_day_button'),
                        label: 'Thử AI',
                        icon: const Icon(Icons.checkroom_outlined),
                        variant: ClosetButtonVariant.secondary,
                        onPressed: () => widget.onTryOn(look.itemIds),
                      ),
                      TactileButton(
                        key: const Key('travel_like_day_button'),
                        label: vm.isLiked(look.itemIds) ? 'Bỏ thích' : 'Thích',
                        icon: Icon(
                          vm.isLiked(look.itemIds)
                              ? Icons.favorite_rounded
                              : Icons.favorite_border_rounded,
                        ),
                        variant: ClosetButtonVariant.secondary,
                        onPressed: () => vm.toggleLike(look.itemIds),
                      ),
                    ],
                  ),
                ],
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _TravelDayPill extends StatelessWidget {
  const _TravelDayPill({
    required this.day,
    required this.dayIndex,
    required this.selected,
    required this.weekdayShort,
    required this.onTap,
  });

  final WeeklyDayPlan day;
  final int dayIndex;
  final bool selected;
  final List<String> weekdayShort;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;
    final date = day.dateTime;
    final fg = selected ? colors.canvas : colors.charcoalInk;
    final weekday = date == null ? 'N${dayIndex + 1}' : weekdayShort[date.weekday - 1];
    final weather = day.weather;

    return Material(
      color: selected ? colors.espressoBlack : colors.warmPebble,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: selected ? colors.espressoBlack : colors.hairlineSand,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 58, minHeight: 74),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(weekday, style: textTheme.labelMedium?.copyWith(color: fg)),
                Text(
                  '${date?.day ?? (dayIndex + 1)}',
                  style: ClosetTypography.tabular(
                    textTheme.titleMedium?.copyWith(color: fg),
                  ),
                ),
                const SizedBox(height: 2),
                if (weather != null)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        weatherIcon(weather.conditionCode),
                        size: 12,
                        color: fg,
                      ),
                      const SizedBox(width: 2),
                      Text(
                        '${weather.tempMaxC.round()}°',
                        style: ClosetTypography.tabular(
                          textTheme.labelSmall?.copyWith(color: fg),
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _TravelPackingListTab extends StatelessWidget {
  const _TravelPackingListTab({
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

class _InfoPill extends StatelessWidget {
  const _InfoPill({
    required this.icon,
    required this.label,
    required this.bg,
    required this.fg,
  });

  final IconData icon;
  final String label;
  final Color bg;
  final Color fg;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: fg),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: textTheme.labelMedium?.copyWith(color: fg),
            ),
          ),
        ],
      ),
    );
  }
}
