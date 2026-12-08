import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../../domain/models/garment_item.dart';
import '../../../core/theme/closet_colors.dart';
import '../../../core/widgets/garment_shimmer.dart';
import '../../auth/view_models/auth_view_model.dart';
import '../view_models/closet_view_model.dart';
import '../widgets/atelier_cabinet_catalog.dart';
import '../widgets/closet_search_grid_view.dart';
import '../widgets/closet_sheets.dart';
import '../widgets/closet_walkin_chrome.dart';
import '../widgets/walkin_cabinet_card.dart';

class ClosetScreen extends StatefulWidget {
  const ClosetScreen({super.key});

  @override
  State<ClosetScreen> createState() => _ClosetScreenState();
}

class _ClosetScreenState extends State<ClosetScreen> {
  final _searchController = TextEditingController();
  final PageController _cabinetPageController = PageController(
    viewportFraction: 0.78,
  );
  final ValueNotifier<double> _pageNotifier = ValueNotifier<double>(0.0);

  int _activeCabinetIndex = 0;
  bool _isSearchMode = false;
  bool _fabVisible = true;
  String? _openingCategory;

  @override
  void initState() {
    super.initState();
    _cabinetPageController.addListener(_onCabinetScroll);
  }

  void _onCabinetScroll() {
    if (!_cabinetPageController.hasClients) return;
    final page = _cabinetPageController.page;
    if (page != null) {
      _pageNotifier.value = page;
    }
  }

  @override
  void dispose() {
    _cabinetPageController.removeListener(_onCabinetScroll);
    _cabinetPageController.dispose();
    _pageNotifier.dispose();
    _searchController.dispose();
    super.dispose();
  }

  void _openAddGarment() {
    context.push('/closet/add');
  }

  Future<void> _handleCabinetTap(int index, AtelierCabinetSpec spec) async {
    if (_openingCategory != null) return;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);

    if (index != _activeCabinetIndex) {
      if (disableAnimations) {
        _cabinetPageController.jumpToPage(index);
      } else {
        await _cabinetPageController.animateToPage(
          index,
          duration: const Duration(milliseconds: 280),
          curve: Curves.easeOutCubic,
        );
      }
      return;
    }

    if (!disableAnimations) {
      setState(() => _openingCategory = spec.category);
      await Future<void>.delayed(const Duration(milliseconds: 250));
      if (!mounted) return;
    }

    await context.push('/closet/cabinet/${spec.category}');
    if (mounted && _openingCategory != null) {
      setState(() => _openingCategory = null);
    }
  }

  void _jumpToCabinet(int index) {
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    if (disableAnimations) {
      _cabinetPageController.jumpToPage(index);
    } else {
      _cabinetPageController.animateToPage(
        index,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final authVm = context.watch<AuthViewModel>();
    final vm = context.watch<ClosetViewModel>();
    final disableAnimations = MediaQuery.disableAnimationsOf(context);

    return AnimatedSwitcher(
      duration: disableAnimations
          ? Duration.zero
          : const Duration(milliseconds: 220),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      child: _isSearchMode
          ? ClosetSearchGridView(
              key: const ValueKey('closet_search_mode'),
              authVm: authVm,
              vm: vm,
              searchController: _searchController,
              fabVisible: _fabVisible,
              onFabVisibilityChanged: (v) => setState(() => _fabVisible = v),
              onExitSearch: () => setState(() => _isSearchMode = false),
              onAccountTap: () => showClosetAccountSheet(context, authVm, vm),
              onAddGarment: _openAddGarment,
            )
          : _buildWalkinMode(context, authVm, vm),
    );
  }

  Widget _buildWalkinMode(
    BuildContext context,
    AuthViewModel authVm,
    ClosetViewModel vm,
  ) {
    final colors = context.closetColors;
    final bottomPadding = MediaQuery.paddingOf(context).bottom;
    final grouped = <String, List<GarmentItem>>{
      for (final spec in AtelierCabinetCatalog.cabinets) spec.category: [],
    };
    for (final item in vm.items) {
      grouped[item.category]?.add(item);
    }

    return SafeArea(
      key: const ValueKey('closet_walkin_mode'),
      bottom: false,
      child: FocusTraversalGroup(
        policy: OrderedTraversalPolicy(),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 14, 4),
              child: ClosetWalkinTopBar(
                weatherPill: vm.weather?.pillText,
                hasSampleItems: vm.hasSampleItems,
                isMutating: vm.isMutating,
                greetingName: authVm.user?.greetingName ?? 'bạn',
                photoUrl: authVm.user?.photoUrl,
                onRefreshWeather: vm.refreshWeather,
                onClearSamples: () =>
                    confirmClearSampleWardrobeDialog(context, vm),
                onOpenSearch: () => setState(() {
                  _fabVisible = true;
                  _isSearchMode = true;
                }),
                onAccountTap: () => showClosetAccountSheet(context, authVm, vm),
              ),
            ),
            if (vm.errorMessage != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                child: ClosetErrorBanner(
                  message: vm.errorMessage!,
                  onDismiss: vm.clearError,
                ),
              ),
            Expanded(
              child: Stack(
                children: [
                  // Oak wooden floor along bottom of Walk-in stage
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    height: 46,
                    child: CustomPaint(
                      painter: OakFloorPainter(
                        plankColor: colors.oakShade.withValues(alpha: 0.72),
                        baseboardColor: colors.oakInterior,
                        inkColor: colors.cabinetInk,
                      ),
                    ),
                  ),
                  // 7 Walk-in Cabinets PageView
                  FocusTraversalOrder(
                    order: const NumericFocusOrder(1),
                    child: ValueListenableBuilder<double>(
                      valueListenable: _pageNotifier,
                      builder: (context, pageValue, _) {
                        return PageView.builder(
                          controller: _cabinetPageController,
                          itemCount: AtelierCabinetCatalog.cabinets.length,
                          onPageChanged: (index) {
                            if (_activeCabinetIndex != index) {
                              setState(() => _activeCabinetIndex = index);
                            }
                          },
                          itemBuilder: (context, index) {
                            final spec = AtelierCabinetCatalog.cabinets[index];
                            final distance = (pageValue - index).abs();
                            final centerFactor =
                                (1.0 - distance).clamp(0.0, 1.0);
                            final categoryItems =
                                grouped[spec.category] ?? const <GarmentItem>[];

                            return Padding(
                              padding: const EdgeInsets.fromLTRB(6, 6, 6, 18),
                              child: WalkinCabinetCard(
                                spec: spec,
                                items: categoryItems,
                                centerFactor: centerFactor,
                                isCentered: index == _activeCabinetIndex,
                                isOpening: _openingCategory == spec.category,
                                onTap: () => _handleCabinetTap(index, spec),
                              ),
                            );
                          },
                        );
                      },
                    ),
                  ),
                  if (vm.isLoading)
                    Positioned.fill(
                      child: Container(
                        color: colors.runway.withValues(alpha: 0.72),
                        child: const GarmentShimmerGrid(),
                      ),
                    )
                  else if (vm.items.isEmpty)
                    Positioned.fill(
                      child: Align(
                        alignment: const Alignment(0, -0.32),
                        child: ClosetEmptyWardrobeCard(
                          isBusy: vm.isMutating,
                          onAddFirst: _openAddGarment,
                          onSeedSample: (!vm.hasSampleItems &&
                                  vm.canSeedSampleFor(authVm.user?.email))
                              ? () => showClosetSamplePackSheet(context, vm)
                              : null,
                        ),
                      ),
                    ),
                  // Terracotta circular + FAB anchored on bottom-right of stage
                  Positioned(
                    right: 16,
                    bottom: 10,
                    child: FocusTraversalOrder(
                      order: const NumericFocusOrder(2),
                      child: ClosetAddGarmentFab(onPressed: _openAddGarment),
                    ),
                  ),
                ],
              ),
            ),
            // 7-Icon Quick-Jump Strip above FloatingNavDock
            Padding(
              padding: EdgeInsets.fromLTRB(12, 6, 12, bottomPadding + 92),
              child: FocusTraversalOrder(
                order: const NumericFocusOrder(3),
                child: ClosetQuickJumpStrip(
                  activeIndex: _activeCabinetIndex,
                  groupedItems: grouped,
                  onSelect: _jumpToCabinet,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
