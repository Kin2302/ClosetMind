import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../../data/services/closet_api_client.dart';
import '../../../../data/services/server_config_store.dart';
import '../../../../domain/models/planner_models.dart';
import '../../../../domain/models/wardrobe_catalog.dart';
import '../../../core/theme/atelier_motion.dart';
import '../../../core/theme/closet_colors.dart';
import '../../../core/theme/closet_typography.dart';
import '../../../core/widgets/atelier_illustration_slot.dart';
import '../../../core/widgets/server_config_sheet.dart';
import '../../../core/widgets/tactile_button.dart';
import '../../fitting_room/view_models/fitting_room_view_model.dart';
import '../../try_on/view_models/try_on_view_model.dart';
import '../view_models/planner_view_model.dart';
import '../widgets/inline_hanger_tray.dart';
import '../widgets/outfit_editorial_card.dart';
import '../widgets/planner_config_sheet.dart';
import '../widgets/quick_suggestion_sheet.dart';
import '../widgets/travel_pack_config_sheet.dart';
import '../widgets/travel_pack_section.dart';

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

class PlannerScreen extends StatefulWidget {
  const PlannerScreen({super.key});

  @override
  State<PlannerScreen> createState() => _PlannerScreenState();
}

class _PlannerScreenState extends State<PlannerScreen> {
  String? _autoOpenedForUid;
  bool _isOpeningRoom = false;

  void _openSheet(Widget sheet) {
    showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => sheet,
    );
  }

  void _openRationaleSheet(WeeklyDayPlan day) {
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;
    final look = day.look;

    showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                header: true,
                child: Text(
                  day.isManuallyEdited ? 'Bộ phối do bạn tự chỉnh' : 'Gợi ý từ Stylist AI',
                  style: textTheme.headlineMedium,
                ),
              ),
              const SizedBox(height: 12),
              if (day.isManuallyEdited)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: colors.softStone,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Text(
                    'Bạn đã thay đổi món trong bộ này nên lời giải thích AI trước đó đã được ẩn để tránh lệch thông tin.',
                    style: textTheme.bodyMedium,
                  ),
                )
              else if (look.explanation.isNotEmpty || look.styleBadges.isNotEmpty)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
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
                          style: textTheme.bodyLarge?.copyWith(
                            color: colors.deepTerracottaInk,
                          ),
                        ),
                      if (look.styleBadges.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            for (final badge in look.styleBadges)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: colors.canvas,
                                  borderRadius: BorderRadius.circular(999),
                                  border: Border.all(
                                    color: colors.terracotta.withValues(alpha: 0.45),
                                  ),
                                ),
                                child: Text(
                                  badge,
                                  style: textTheme.labelMedium?.copyWith(
                                    color: colors.deepTerracottaInk,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ],
                    ],
                  ),
                )
              else
                Text(
                  'Chưa có giải thích chi tiết cho bộ phối này.',
                  style: textTheme.bodyMedium,
                ),
              if (day.hasAdjacentRepeat) ...[
                const SizedBox(height: 10),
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
      ),
    );
  }

  void _openTryOn(List<String> itemIds) {
    final tryOnVm = context.read<TryOnViewModel>();
    final ok = tryOnVm.selectOutfitByIds(itemIds);
    if (!ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Bộ này chưa có món phù hợp để thử đồ AI.'),
        ),
      );
      return;
    }
    context.go('/try-on');
  }

  Future<void> _openQuickFittingRoom(PlannerViewModel vm) async {
    if (_isOpeningRoom || vm.isBusy) return;
    final outfits = vm.buildRoomOutfitsForCurrentMode();
    if (outfits.isEmpty) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text('Chưa có món đồ hợp lệ để đưa vào Phòng chung.'),
          ),
        );
      return;
    }

    final fittingRoomVm = context.read<FittingRoomViewModel>();
    final title = vm.mode == PlannerMode.travel && vm.travelPlan != null
        ? 'Vali ${vm.travelPlan!.destination} (${vm.travelPlan!.days.length} ngày)'
        : 'Phối đồ tuần (${vm.plan?.days.length ?? outfits.length} ngày)';

    setState(() => _isOpeningRoom = true);
    try {
      final room = await fittingRoomVm.createRoomWithOutfits(
        title: title,
        outfits: outfits,
        allowGuestContribute: true,
        openInviteOnEnter: true,
      );
      if (!mounted) return;
      if (room == null) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(
                fittingRoomVm.errorMessage ??
                    'Không thể mở Phòng thử đồ chung lúc này.',
              ),
            ),
          );
        return;
      }
      context.go('/fitting-room');
    } finally {
      if (mounted) {
        setState(() => _isOpeningRoom = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<PlannerViewModel>();
    final uid = vm.currentUid;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);

    if (vm.pendingQuickOpen) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (vm.consumePendingQuickOpen()) {
          _openSheet(const QuickSuggestionSheet());
        }
      });
    } else if (uid != null &&
        vm.mode == PlannerMode.weekly &&
        _autoOpenedForUid != uid &&
        !vm.isLoading &&
        vm.canMakeOutfit &&
        vm.plan == null &&
        !vm.isGenerating) {
      _autoOpenedForUid = uid;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _openSheet(const PlannerConfigSheet());
      });
    }

    final textTheme = Theme.of(context).textTheme;
    final bottomPadding = MediaQuery.paddingOf(context).bottom;
    final scrollBottomPadding = vm.isInlineEditing
        ? bottomPadding + 230
        : bottomPadding + 130;

    return SafeArea(
      bottom: false,
      child: Stack(
        children: [
          SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(20, 12, 20, scrollBottomPadding),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Semantics(
                        header: true,
                        child: Text(
                          vm.mode == PlannerMode.travel
                              ? 'Vali du lịch'
                              : 'Lịch tuần',
                          style: textTheme.headlineLarge,
                        ),
                      ),
                    ),
                    _HeaderCircleButton(
                      key: const Key('planner_config_button'),
                      tooltip: vm.mode == PlannerMode.travel
                          ? 'Thiết lập Vali du lịch'
                          : 'Cấu hình lịch tuần',
                      icon: Icons.tune_rounded,
                      onPressed: () => _openSheet(
                        vm.mode == PlannerMode.travel
                            ? const TravelPackConfigSheet()
                            : const PlannerConfigSheet(),
                      ),
                    ),
                    const SizedBox(width: 6),
                    _HeaderCircleButton(
                      key: const Key('quick_suggest_open_button'),
                      tooltip: 'Phối nhanh hôm nay',
                      icon: Icons.auto_awesome_outlined,
                      onPressed: () => _openSheet(const QuickSuggestionSheet()),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                _PlannerModeSwitcher(
                  mode: vm.mode,
                  onSelect: vm.setMode,
                ),
                if (vm.errorMessage != null) ...[
                  const SizedBox(height: 10),
                  _MessageBanner(
                    message: vm.errorMessage!,
                    isError: true,
                    onDismiss: vm.clearMessages,
                  ),
                ] else if (vm.noticeMessage != null) ...[
                  const SizedBox(height: 10),
                  _MessageBanner(
                    message: vm.noticeMessage!,
                    onDismiss: vm.clearMessages,
                  ),
                ],
                const SizedBox(height: 14),
                AnimatedSwitcher(
                  duration: disableAnimations
                      ? Duration.zero
                      : AtelierMotion.fast,
                  switchInCurve: AtelierMotion.easeOut,
                  switchOutCurve: AtelierMotion.easeIn,
                  transitionBuilder: (child, animation) {
                    if (disableAnimations) return child;
                    final isTravel = vm.mode == PlannerMode.travel;
                    final offset = isTravel
                        ? const Offset(0.05, 0)
                        : const Offset(-0.05, 0);
                    return FadeTransition(
                      opacity: animation,
                      child: SlideTransition(
                        position: Tween<Offset>(
                          begin: offset,
                          end: Offset.zero,
                        ).animate(animation),
                        child: child,
                      ),
                    );
                  },
                  child: KeyedSubtree(
                    key: ValueKey(vm.mode),
                    child: vm.isLoading
                        ? Center(
                            child: Padding(
                              padding: const EdgeInsets.all(28),
                              child: Semantics(
                                container: true,
                                liveRegion: true,
                                child: const CircularProgressIndicator(
                                  semanticsLabel: 'Đang tải lịch tuần',
                                ),
                              ),
                            ),
                          )
                        : vm.mode == PlannerMode.travel
                        ? TravelPackSection(
                            vm: vm,
                            isOpeningRoom: _isOpeningRoom,
                            onOpenConfig: () =>
                                _openSheet(const TravelPackConfigSheet()),
                            onOpenRationale: _openRationaleSheet,
                            onTryOn: _openTryOn,
                            onOpenRoom: () => _openQuickFittingRoom(vm),
                          )
                        : vm.isGenerating
                        ? const _GeneratingStoryStage()
                        : !vm.canMakeOutfit
                        ? const _NeedMoreGarments()
                        : vm.plan == null
                        ? _EmptyPlannerStage(
                            onOpenConfig: () =>
                                _openSheet(const PlannerConfigSheet()),
                            onOpenQuick: () =>
                                _openSheet(const QuickSuggestionSheet()),
                          )
                        : _PlanSection(
                            vm: vm,
                            isOpeningRoom: _isOpeningRoom,
                            onOpenRationale: _openRationaleSheet,
                            onTryOn: _openTryOn,
                            onOpenRoom: () => _openQuickFittingRoom(vm),
                          ),
                  ),
                ),
              ],
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: AnimatedSwitcher(
              duration: disableAnimations
                  ? Duration.zero
                  : const Duration(milliseconds: 220),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeInCubic,
              transitionBuilder: (child, animation) {
                if (disableAnimations) return child;
                return SlideTransition(
                  position: Tween<Offset>(
                    begin: const Offset(0, 1),
                    end: Offset.zero,
                  ).animate(animation),
                  child: child,
                );
              },
              child: vm.isInlineEditing
                  ? InlineHangerTray(vm: vm)
                  : const SizedBox.shrink(),
            ),
          ),
        ],
      ),
    );
  }
}

class _HeaderCircleButton extends StatelessWidget {
  const _HeaderCircleButton({
    super.key,
    required this.tooltip,
    required this.icon,
    required this.onPressed,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    return Semantics(
      button: true,
      label: tooltip,
      child: Tooltip(
        message: tooltip,
        excludeFromSemantics: true,
        child: Material(
          color: colors.warmPebble,
          shape: CircleBorder(
            side: BorderSide(color: colors.hairlineSand),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onPressed,
            child: SizedBox(
              width: 48,
              height: 48,
              child: Icon(icon, size: 22, color: colors.charcoalInk),
            ),
          ),
        ),
      ),
    );
  }
}

class _GeneratingStoryStage extends StatelessWidget {
  const _GeneratingStoryStage();

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;
    return Semantics(
      key: const Key('planner_loading_stage'),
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
              'Đang soạn đồ cho tuần mới...',
              style: textTheme.headlineMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 6),
            Text(
              'Chọn trang phục hợp thời tiết và gu của bạn.',
              style: textTheme.bodySmall,
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptyPlannerStage extends StatelessWidget {
  const _EmptyPlannerStage({
    required this.onOpenConfig,
    required this.onOpenQuick,
  });

  final VoidCallback onOpenConfig;
  final VoidCallback onOpenQuick;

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
            child: Text('Chưa có lịch tuần', style: textTheme.headlineMedium),
          ),
          const SizedBox(height: 14),
          TactileButton(
            key: const Key('empty_open_config_button'),
            label: 'Tạo lịch tuần',
            icon: const Icon(Icons.calendar_month_outlined),
            expanded: true,
            onPressed: onOpenConfig,
          ),
          const SizedBox(height: 10),
          TactileButton(
            label: 'Phối nhanh hôm nay',
            icon: const Icon(Icons.auto_awesome_outlined),
            variant: ClosetButtonVariant.aiAccent,
            expanded: true,
            onPressed: onOpenQuick,
          ),
        ],
      ),
    );
  }
}

class _MessageBanner extends StatelessWidget {
  const _MessageBanner({
    required this.message,
    required this.onDismiss,
    this.isError = false,
  });

  final String message;
  final bool isError;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 4, 4, 4),
      decoration: BoxDecoration(
        color: isError ? colors.crimsonContainer : colors.terracottaWash,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              container: true,
              liveRegion: true,
              child: Text(
                message,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: isError ? colors.crimson : colors.deepTerracottaInk,
                ),
              ),
            ),
          ),
          if (kAllowServerUrlOverride &&
              isError &&
              ClosetApiClient.isConnectionErrorMessage(message))
            TextButton(
              key: const Key('banner_change_ip_button'),
              style: TextButton.styleFrom(
                minimumSize: const Size(48, 48),
                foregroundColor: colors.crimson,
              ),
              onPressed: () => showServerConfigSheet(context),
              child: const Text('Đổi IP'),
            ),
          IconButton(
            tooltip: 'Đóng thông báo',
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            onPressed: onDismiss,
            icon: const Icon(Icons.close_rounded, size: 18),
          ),
        ],
      ),
    );
  }
}

class _NeedMoreGarments extends StatelessWidget {
  const _NeedMoreGarments();

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.softStone,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(
              'Tủ đồ chưa đủ để phối',
              style: textTheme.headlineMedium,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Cần ít nhất 1 Áo + 1 Quần/Chân váy, hoặc 1 Váy liền + 1 Giày.',
            style: textTheme.bodyMedium,
          ),
          const SizedBox(height: 14),
          TactileButton(
            key: const Key('planner_add_garment_button'),
            label: 'Thêm đồ vào tủ',
            icon: const Icon(Icons.add_rounded),
            onPressed: () => context.push('/closet/add'),
          ),
        ],
      ),
    );
  }
}

class _PlannerModeSwitcher extends StatelessWidget {
  const _PlannerModeSwitcher({
    required this.mode,
    required this.onSelect,
  });

  final PlannerMode mode;
  final ValueChanged<PlannerMode> onSelect;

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
          _ModeTabButton(
            key: const Key('planner_mode_weekly'),
            icon: Icons.calendar_today_outlined,
            label: 'Lịch tuần',
            selected: mode == PlannerMode.weekly,
            onTap: () {
              if (mode != PlannerMode.weekly) AtelierHaptics.selection();
              onSelect(PlannerMode.weekly);
            },
          ),
          _ModeTabButton(
            key: const Key('planner_mode_travel'),
            icon: Icons.luggage_outlined,
            label: 'Vali du lịch',
            selected: mode == PlannerMode.travel,
            onTap: () {
              if (mode != PlannerMode.travel) AtelierHaptics.selection();
              onSelect(PlannerMode.travel);
            },
          ),
        ],
      ),
    );
  }
}

class _ModeTabButton extends StatelessWidget {
  const _ModeTabButton({
    super.key,
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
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
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        icon,
                        size: 17,
                        color: selected ? colors.canvas : colors.warmUmber,
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: textTheme.labelLarge?.copyWith(
                            color: selected ? colors.canvas : colors.charcoalInk,
                          ),
                        ),
                      ),
                    ],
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

class _PlanSection extends StatefulWidget {
  const _PlanSection({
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
  State<_PlanSection> createState() => _PlanSectionState();
}

class _PlanSectionState extends State<_PlanSection> {
  int _lastIndex = 0;
  double _slideDirection = 1.0;

  @override
  void didUpdateWidget(covariant _PlanSection oldWidget) {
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
                        label: 'Mời duyệt đồ',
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
      enabled: true,
      selected: selected,
      onTap: onTap,
      label: [
        date != null
            ? '${_weekdayNames[date.weekday - 1]} ${date.day}/${date.month}'
            : day.date,
        if (weather != null) '${weather.conditionVi}, ${weather.rangeText}',
        if (worn) 'đã mặc',
      ].join(', '),
      excludeSemantics: true,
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
    );
  }
}
