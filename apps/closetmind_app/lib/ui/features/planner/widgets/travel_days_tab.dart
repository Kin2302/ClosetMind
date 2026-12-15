import 'package:flutter/material.dart';

import '../../../../domain/models/planner_models.dart';
import '../../../../domain/models/travel_packing_models.dart';
import '../../../core/theme/atelier_motion.dart';
import '../../../core/theme/closet_colors.dart';
import '../../../core/theme/closet_typography.dart';
import '../../../core/widgets/tactile_button.dart';
import '../view_models/planner_view_model.dart';
import 'fashion_ai_feedback.dart';
import 'outfit_editorial_card.dart';

class TravelDaysTab extends StatefulWidget {
  const TravelDaysTab({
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
  State<TravelDaysTab> createState() => _TravelDaysTabState();
}

class _TravelDaysTabState extends State<TravelDaysTab> {
  int _lastIndex = 0;
  double _slideDirection = 1.0;

  @override
  void didUpdateWidget(covariant TravelDaysTab oldWidget) {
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
                  weekdayNames: widget.weekdayNames,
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
        if (vm.travelExhaustedDayIndex == index && !vm.isInlineEditing) ...[
          ExhaustedRotationBanner(
            message: vm.noticeMessage,
            busy: isSwapping,
            onReset: () => vm.swapTravelDay(index, resetSkipped: true),
          ),
          const SizedBox(height: 12),
        ],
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
                            : '${widget.weekdayNames[date.weekday - 1]}, ${date.day}/${date.month} · ${travelOccasionLabel(day.occasion)}',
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
    required this.weekdayNames,
    required this.weekdayShort,
    required this.onTap,
  });

  final WeeklyDayPlan day;
  final int dayIndex;
  final bool selected;
  final List<String> weekdayNames;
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

    return Semantics(
      button: true,
      selected: selected,
      label: [
        date != null
            ? '${weekdayNames[date.weekday - 1]} ${date.day}/${date.month}'
            : 'Ngày ${dayIndex + 1}',
        if (weather != null) '${weather.conditionVi}, ${weather.rangeText}',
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
        ),
      ),
    );
  }
}
