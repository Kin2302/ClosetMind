import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../../domain/models/planner_models.dart';
import '../../../../domain/models/wardrobe_catalog.dart';
import '../../../core/theme/atelier_motion.dart';
import '../../../core/theme/closet_colors.dart';
import '../../../core/theme/closet_typography.dart';
import '../../../core/widgets/tactile_button.dart';
import '../view_models/planner_view_model.dart';
import 'fashion_ai_feedback.dart';
import 'outfit_editorial_card.dart';

const _weekdayNames = [
  'Thứ Hai',
  'Thứ Ba',
  'Thứ Tư',
  'Thứ Năm',
  'Thứ Sáu',
  'Thứ Bảy',
  'Chủ nhật',
];
const _weekdayShort = ['T2', 'T3', 'T4', 'T5', 'T6', 'T7', 'CN'];

class WeeklyPlanSection extends StatefulWidget {
  const WeeklyPlanSection({
    super.key,
    required this.vm,
    required this.isOpeningRoom,
    required this.onOpenRationale,
    required this.onTryOn,
    required this.onOpenRoom,
  });

  final PlannerViewModel vm;
  final bool isOpeningRoom;
  final ValueChanged<WeeklyDayPlan> onOpenRationale;
  final ValueChanged<List<String>> onTryOn;
  final VoidCallback onOpenRoom;

  @override
  State<WeeklyPlanSection> createState() => _WeeklyPlanSectionState();
}

class _WeeklyPlanSectionState extends State<WeeklyPlanSection> {
  int _lastIndex = 0;
  double _slideDirection = 1.0;

  @override
  void didUpdateWidget(covariant WeeklyPlanSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    final nextIndex = widget.vm.selectedDay;
    if (nextIndex != _lastIndex) {
      _slideDirection = nextIndex > _lastIndex ? 1.0 : -1.0;
      _lastIndex = nextIndex;
    }
  }

  @override
  Widget build(BuildContext context) {
    final vm = widget.vm;
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final plan = vm.plan!;
    final index = vm.selectedDay.clamp(0, plan.days.length - 1);
    final day = plan.days[index];
    final look = day.pruned(vm.validItemIds)?.look;
    final date = day.dateTime;
    final isToday = day.date == dateKey(DateTime.now());
    final isSwapping = vm.swappingIndex == index;

    final removableIds = look == null
        ? const <String>{}
        : {
            for (final id in look.itemIds)
              if (vm.canRemoveGarmentFromSelectedDay(id)) id,
          };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (vm.hasUnsavedDraft && !vm.isInlineEditing) ...[
          _DraftPlanBanner(vm: vm),
          const SizedBox(height: 12),
        ],
        if (vm.weeklyUnderstood.isNotEmpty && !vm.isInlineEditing) ...[
          AiUnderstoodBar(items: vm.weeklyUnderstood),
          const SizedBox(height: 12),
        ],
        if (vm.weeklyExhaustedDayIndex == index && !vm.isInlineEditing) ...[
          ExhaustedRotationBanner(
            message: vm.noticeMessage,
            busy: isSwapping,
            onReset: () => vm.swapDay(index, resetSkipped: true),
          ),
          const SizedBox(height: 12),
        ],
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < plan.days.length; i++) ...[
                  if (i > 0) const SizedBox(width: 8),
                  _DayPill(
                    day: plan.days[i],
                    selected: i == index,
                    worn: vm.isDayWorn(i),
                    onTap: () {
                      if (i != index) AtelierHaptics.selection();
                      vm.selectDay(i);
                    },
                  ),
                ],
              ],
            ),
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
            key: ValueKey('${index}_${day.date}'),
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: Text(
                        date == null
                            ? day.date
                            : '${_weekdayNames[date.weekday - 1]}, ${date.day}/${date.month} · ${WardrobeCatalog.occasionLabel(day.occasion)}',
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
              if (day.weather?.detailLine != null)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    day.weather!.detailLine!,
                    style: ClosetTypography.tabular(textTheme.bodySmall),
                  ),
                ),
              if (day.note != null && day.note!.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text('Ghi chú: ${day.note}', style: textTheme.bodySmall),
                ),
              const SizedBox(height: 10),
              if (isSwapping)
                const LinearProgressIndicator(
                  minHeight: 3,
                  semanticsLabel: 'Đang đổi bộ đồ',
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
                    'Bộ này có món đã bị xóa khỏi tủ. Hãy tạo lại lịch tuần.',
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
                        key: const Key('swap_day_button'),
                        label: 'Đổi AI',
                        icon: const Icon(Icons.swap_horiz_rounded),
                        variant: ClosetButtonVariant.aiAccent,
                        isLoading: isSwapping,
                        onPressed: vm.isBusy ? null : () => vm.swapDay(index),
                      ),
                      TactileButton(
                        key: const Key('try_on_day_button'),
                        label: 'Thử AI',
                        icon: const Icon(Icons.checkroom_outlined),
                        variant: ClosetButtonVariant.secondary,
                        onPressed: () => widget.onTryOn(look.itemIds),
                      ),
                      TactileButton(
                        key: const Key('like_day_button'),
                        label: vm.isLiked(look.itemIds) ? 'Bỏ thích' : 'Thích',
                        icon: Icon(
                          vm.isLiked(look.itemIds)
                              ? Icons.favorite_rounded
                              : Icons.favorite_border_rounded,
                        ),
                        variant: ClosetButtonVariant.secondary,
                        onPressed: () => vm.toggleLike(look.itemIds),
                      ),
                      if (!vm.hasUnsavedDraft && day.wornAt != null)
                        const TactileButton(
                          key: Key('worn_day_done'),
                          label: 'Đã mặc',
                          icon: Icon(Icons.check_circle_outline),
                          variant: ClosetButtonVariant.secondary,
                          onPressed: null,
                        )
                      else if (!vm.hasUnsavedDraft && isToday)
                        TactileButton(
                          key: const Key('worn_day_button'),
                          label: 'Đã mặc',
                          icon: const Icon(Icons.check_rounded),
                          variant: ClosetButtonVariant.secondary,
                          isLoading: vm.isMutating,
                          onPressed:
                              vm.isBusy ? null : () => vm.markDayWorn(index),
                        ),
                      TactileButton(
                        key: const Key('weekly_open_room_button'),
                        label: 'Phòng phối đồ chung',
                        icon: const Icon(Icons.groups_outlined),
                        variant: ClosetButtonVariant.secondary,
                        isLoading: widget.isOpeningRoom,
                        onPressed: vm.isBusy || widget.isOpeningRoom
                            ? null
                            : widget.onOpenRoom,
                      ),
                    ],
                  ),
                ],
              ],
            ],
          ),
        ),
        if (vm.weeklyMissingItems.isNotEmpty && !vm.isInlineEditing) ...[
          const SizedBox(height: 14),
          MissingItemsCard(
            items: vm.weeklyMissingItems,
            onAddMissingItem: (category) =>
                GoRouter.maybeOf(context)?.push('/closet/add?category=$category'),
          ),
        ],
      ],
    );
  }
}

class _DraftPlanBanner extends StatelessWidget {
  const _DraftPlanBanner({required this.vm});

  final PlannerViewModel vm;

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;
    return Container(
      key: const Key('draft_plan_banner'),
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colors.terracottaWash,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colors.terracotta),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            container: true,
            liveRegion: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Bản nháp chưa lưu',
                  style: textTheme.titleSmall?.copyWith(
                    color: colors.deepTerracottaInk,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Chạm món để đổi trực tiếp hoặc bấm Lưu lịch này.',
                  style: textTheme.bodySmall?.copyWith(color: colors.charcoalInk),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              TactileButton(
                key: const Key('confirm_draft_plan_button'),
                label: 'Lưu lịch này',
                icon: const Icon(Icons.check_rounded),
                isLoading: vm.isSavingDraft,
                onPressed: vm.isBusy ? null : vm.confirmDraftPlan,
              ),
              TactileButton(
                key: const Key('discard_draft_plan_button'),
                label: 'Hủy nháp',
                variant: ClosetButtonVariant.secondary,
                onPressed: vm.isBusy ? null : vm.discardDraftPlan,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _DayPill extends StatelessWidget {
  const _DayPill({
    required this.day,
    required this.selected,
    required this.worn,
    required this.onTap,
  });

  final WeeklyDayPlan day;
  final bool selected;
  final bool worn;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;
    final date = day.dateTime;
    final fg = selected ? colors.canvas : colors.charcoalInk;
    final weekday = date == null ? '' : _weekdayShort[date.weekday - 1];
    final weather = day.weather;

    return Semantics(
      button: true,
      selected: selected,
      label: [
        date != null
            ? '${_weekdayNames[date.weekday - 1]} ${date.day}/${date.month}'
            : day.date,
        if (weather != null) '${weather.conditionVi}, ${weather.rangeText}',
        if (worn) 'đã mặc',
      ].join(', '),
      child: Material(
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
          child: ExcludeSemantics(
            child: ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 58, minHeight: 78),
              child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    weekday,
                    style: textTheme.labelMedium?.copyWith(color: fg),
                  ),
                  Text(
                    '${date?.day ?? ''}',
                    style: ClosetTypography.tabular(
                      textTheme.titleMedium?.copyWith(color: fg),
                    ),
                  ),
                  const SizedBox(height: 2),
                  if (weather != null)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.center,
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
                    )
                  else if (worn)
                    Icon(
                      Icons.check_rounded,
                      size: 14,
                      color: selected ? colors.canvas : colors.deepSage,
                    )
                  else
                    const SizedBox(height: 14),
                ],
              ),
            ),
          ),
          ),
        ),
      ),
    );
  }
}
