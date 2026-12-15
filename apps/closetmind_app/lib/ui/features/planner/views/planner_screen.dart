import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../core/theme/atelier_motion.dart';
import '../../fitting_room/view_models/fitting_room_view_model.dart';
import '../../try_on/view_models/try_on_view_model.dart';
import '../view_models/planner_view_model.dart';
import '../widgets/inline_hanger_tray.dart';
import '../widgets/planner_config_sheet.dart';
import '../widgets/planner_stage_widgets.dart';
import '../widgets/quick_suggestion_sheet.dart';
import '../widgets/travel_pack_config_sheet.dart';
import '../widgets/travel_pack_section.dart';
import '../widgets/weekly_plan_section.dart';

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
          _openSheet(QuickSuggestionSheet(onTryOn: _openTryOn));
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
                    PlannerHeaderCircleButton(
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
                    PlannerHeaderCircleButton(
                      key: const Key('quick_suggest_open_button'),
                      tooltip: 'Phối nhanh hôm nay',
                      icon: Icons.auto_awesome_outlined,
                      onPressed: () =>
                          _openSheet(QuickSuggestionSheet(onTryOn: _openTryOn)),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                PlannerModeSwitcher(
                  mode: vm.mode,
                  onSelect: vm.setMode,
                ),
                if (vm.errorMessage != null) ...[
                  const SizedBox(height: 10),
                  PlannerMessageBanner(
                    message: vm.errorMessage!,
                    isError: true,
                    onDismiss: vm.clearMessages,
                  ),
                ] else if (vm.noticeMessage != null) ...[
                  const SizedBox(height: 10),
                  PlannerMessageBanner(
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
                            onOpenRationale: (day) =>
                                showPlannerRationaleSheet(context, day),
                            onTryOn: _openTryOn,
                            onOpenRoom: () => _openQuickFittingRoom(vm),
                          )
                        : vm.isGenerating
                        ? const PlannerGeneratingStage()
                        : !vm.canMakeOutfit
                        ? const PlannerNeedMoreGarments()
                        : vm.plan == null
                        ? PlannerEmptyStage(
                            onOpenConfig: () =>
                                _openSheet(const PlannerConfigSheet()),
                            onOpenQuick: () => _openSheet(
                                QuickSuggestionSheet(onTryOn: _openTryOn),
                              ),
                          )
                        : WeeklyPlanSection(
                            vm: vm,
                            isOpeningRoom: _isOpeningRoom,
                            onOpenRationale: (day) =>
                                showPlannerRationaleSheet(context, day),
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
