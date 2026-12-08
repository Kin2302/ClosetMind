import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../../data/seed/sample_garments_seed.dart';
import '../../../../data/services/closet_api_client.dart';
import '../../../../data/services/server_config_store.dart';
import '../../../../domain/models/garment_item.dart';
import '../../../../domain/models/wardrobe_catalog.dart';
import '../../../core/theme/closet_colors.dart';
import '../../../core/theme/closet_typography.dart';
import '../../../core/widgets/garment_shimmer.dart';
import '../../../core/widgets/server_config_sheet.dart';
import '../../../core/widgets/tactile_button.dart';
import '../../auth/view_models/auth_view_model.dart';
import '../view_models/closet_view_model.dart';
import '../widgets/atelier_cabinet_catalog.dart';
import '../widgets/garment_card.dart';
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

  Future<void> _confirmClearSamples(ClosetViewModel vm) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Xóa tủ đồ mẫu?'),
        content: const Text(
          'Toàn bộ món đồ mẫu sẽ được xóa khỏi tủ. Những món đồ thật bạn tự thêm vẫn được giữ nguyên.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Hủy'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(
              'Xóa đồ mẫu',
              style: TextStyle(color: context.closetColors.crimson),
            ),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await vm.clearSampleWardrobe();
    }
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

  void _showSamplePackPickerSheet(ClosetViewModel closetVm) {
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;
    final activePack = closetVm.loadedSamplePack;

    showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: colors.hairlineSand,
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ),
              const SizedBox(height: 18),
              Semantics(
                header: true,
                child: Text(
                  'Chọn bộ tủ đồ mẫu',
                  style: textTheme.headlineMedium,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Đồ mẫu giúp bạn thử nhanh AI phối đồ và thử đồ ảo. Món đồ thật bạn tự thêm luôn được giữ nguyên.',
                style: textTheme.bodySmall?.copyWith(color: colors.warmUmber),
              ),
              const SizedBox(height: 16),
              for (final option in kSamplePackOptions) ...[
                Material(
                  color: activePack == option.id
                      ? colors.sageMist
                      : colors.softStone,
                  borderRadius: BorderRadius.circular(16),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    key: Key('sample_pack_option_${option.id.name}'),
                    onTap: () async {
                      Navigator.of(sheetContext).pop();
                      await closetVm.seedSampleWardrobe(pack: option.id);
                    },
                    child: Container(
                      constraints: const BoxConstraints(minHeight: 68),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 14,
                      ),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: activePack == option.id
                              ? colors.deepSage
                              : colors.hairlineSand,
                        ),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Flexible(
                                      child: Text(
                                        option.label,
                                        style: textTheme.titleMedium,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      '${option.count} món',
                                      style: ClosetTypography.tabular(
                                        textTheme.labelMedium?.copyWith(
                                          color: colors.deepTerracottaInk,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  option.summary,
                                  style: textTheme.bodySmall?.copyWith(
                                    color: colors.warmUmber,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 10),
                          if (activePack == option.id)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: colors.deepSage,
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                'Đang dùng',
                                style: textTheme.labelSmall?.copyWith(
                                  color: colors.canvas,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            )
                          else
                            Icon(
                              Icons.arrow_forward_ios_rounded,
                              size: 16,
                              color: colors.warmUmber,
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
              ],
            ],
          ),
        ),
      ),
    );
  }

  void _showAccountSheet(AuthViewModel authVm, ClosetViewModel closetVm) {
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;
    final user = authVm.user;
    final canSeedSamples = closetVm.canSeedSampleFor(user?.email);

    showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: colors.hairlineSand,
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ),
              const SizedBox(height: 18),
              Semantics(
                header: true,
                child: Text(
                  user?.displayName?.isNotEmpty == true
                      ? user!.displayName!
                      : 'Tài khoản ClosetMind',
                  style: textTheme.headlineMedium,
                ),
              ),
              if (user?.email.isNotEmpty == true) ...[
                const SizedBox(height: 4),
                Text(user!.email, style: textTheme.bodySmall),
              ],
              const SizedBox(height: 20),
              if (canSeedSamples) ...[
                TactileButton(
                  key: const Key('seed_sample_button'),
                  label: closetVm.hasSampleItems
                      ? 'Đổi bộ tủ đồ mẫu (Nam / Nữ)'
                      : 'Nạp tủ đồ mẫu (Nam / Nữ)',
                  icon: const Icon(Icons.auto_awesome_outlined),
                  variant: ClosetButtonVariant.aiAccent,
                  expanded: true,
                  onPressed: () {
                    Navigator.of(sheetContext).pop();
                    _showSamplePackPickerSheet(closetVm);
                  },
                ),
                const SizedBox(height: 10),
              ],
              if (kAllowServerUrlOverride)
                Builder(
                  builder: (btnCtx) {
                    final currentUrl = context.read<ClosetApiClient>().baseUrl;
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        TactileButton(
                          key: const Key('open_server_config_button'),
                          label: 'Cấu hình máy chủ (LAN / Dev)',
                          icon: const Icon(Icons.dns_outlined),
                          variant: ClosetButtonVariant.secondary,
                          expanded: true,
                          onPressed: () {
                            Navigator.of(sheetContext).pop();
                            showServerConfigSheet(context);
                          },
                        ),
                        const SizedBox(height: 4),
                        Text(
                          currentUrl,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: ClosetTypography.tabular(
                            textTheme.bodySmall?.copyWith(color: colors.warmUmber),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              const SizedBox(height: 12),
              TactileButton(
                label: 'Đăng xuất',
                icon: const Icon(Icons.logout_rounded),
                variant: ClosetButtonVariant.destructive,
                expanded: true,
                onPressed: () async {
                  Navigator.of(sheetContext).pop();
                  await authVm.signOut();
                },
              ),
            ],
          ),
        ),
      ),
    );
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
          ? _buildSearchGridMode(context, authVm, vm)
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
            child: _WalkinTopBar(
              weatherPill: vm.weather?.pillText,
              hasSampleItems: vm.hasSampleItems,
              isMutating: vm.isMutating,
              greetingName: authVm.user?.greetingName ?? 'bạn',
              photoUrl: authVm.user?.photoUrl,
              onRefreshWeather: vm.refreshWeather,
              onClearSamples: () => _confirmClearSamples(vm),
              onOpenSearch: () => setState(() {
                _fabVisible = true;
                _isSearchMode = true;
              }),
              onAccountTap: () => _showAccountSheet(authVm, vm),
            ),
          ),
          if (vm.errorMessage != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
              child: _ErrorBanner(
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
                    painter: _OakFloorPainter(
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
                      child: _EmptyWardrobeState(
                        isBusy: vm.isMutating,
                        onAddFirst: _openAddGarment,
                        onSeedSample: (!vm.hasSampleItems &&
                                vm.canSeedSampleFor(authVm.user?.email))
                            ? () => _showSamplePackPickerSheet(vm)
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
                    child: _AddGarmentFab(onPressed: _openAddGarment),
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
              child: _QuickJumpCategoryStrip(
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

  Widget _buildSearchGridMode(
    BuildContext context,
    AuthViewModel authVm,
    ClosetViewModel vm,
  ) {
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;
    final filtered = vm.filteredItems;
    final bottomPadding = MediaQuery.paddingOf(context).bottom;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);

    return FocusTraversalGroup(
      key: const ValueKey('closet_search_mode'),
      policy: OrderedTraversalPolicy(),
      child: Stack(
        children: [
          FocusTraversalOrder(
            order: const NumericFocusOrder(1),
            child: SafeArea(
              bottom: false,
              child: RefreshIndicator(
                color: colors.espressoBlack,
                backgroundColor: colors.canvas,
                onRefresh: vm.refreshWeather,
                child: NotificationListener<UserScrollNotification>(
                  onNotification: (notification) {
                    if (notification.direction == ScrollDirection.reverse &&
                        notification.metrics.pixels > 24 &&
                        _fabVisible) {
                      setState(() => _fabVisible = false);
                    } else if ((notification.direction ==
                                ScrollDirection.forward ||
                            notification.metrics.pixels <= 16) &&
                        !_fabVisible) {
                      setState(() => _fabVisible = true);
                    }
                    return false;
                  },
                  child: CustomScrollView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    slivers: [
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  IconButton(
                                    key: const Key('closet_walkin_toggle_button'),
                                    tooltip: 'Quay lại phòng tủ',
                                    onPressed: () =>
                                        setState(() => _isSearchMode = false),
                                    icon: Icon(
                                      Icons.arrow_back_rounded,
                                      color: colors.charcoalInk,
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  Expanded(
                                    child: Semantics(
                                      header: true,
                                      child: Text(
                                        'Tìm kiếm tủ đồ',
                                        style: textTheme.headlineMedium,
                                      ),
                                    ),
                                  ),
                                  _AccountAvatarButton(
                                    greetingName:
                                        authVm.user?.greetingName ?? 'bạn',
                                    photoUrl: authVm.user?.photoUrl,
                                    onTap: () => _showAccountSheet(authVm, vm),
                                  ),
                                ],
                              ),
                              if (vm.errorMessage != null) ...[
                                const SizedBox(height: 8),
                                _ErrorBanner(
                                  message: vm.errorMessage!,
                                  onDismiss: vm.clearError,
                                ),
                              ],
                              const SizedBox(height: 10),
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                ),
                                child: TextField(
                                  key: const Key('closet_search_field'),
                                  controller: _searchController,
                                  onChanged: vm.setSearchQuery,
                                  decoration: InputDecoration(
                                    labelText: 'Tìm kiếm món đồ',
                                    hintText: 'Tên món, màu sắc, phong cách...',
                                    prefixIcon: Icon(
                                      Icons.search_rounded,
                                      color: colors.warmUmber,
                                    ),
                                    suffixIcon: vm.searchQuery.isNotEmpty
                                        ? IconButton(
                                            tooltip: 'Xóa tìm kiếm',
                                            onPressed: () {
                                              _searchController.clear();
                                              vm.setSearchQuery('');
                                            },
                                            icon: const Icon(
                                              Icons.close_rounded,
                                            ),
                                          )
                                        : null,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      SliverToBoxAdapter(
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          padding: const EdgeInsets.fromLTRB(20, 12, 20, 6),
                          child: Row(
                            children: [
                              for (var i = 0;
                                  i < WardrobeCatalog.filterCategories.length;
                                  i++) ...[
                                _CategoryChip(
                                  key: Key(
                                    'category_chip_${WardrobeCatalog.filterCategories[i]}',
                                  ),
                                  label: WardrobeCatalog.categoryLabel(
                                    WardrobeCatalog.filterCategories[i],
                                  ),
                                  selected:
                                      vm.selectedCategory ==
                                      WardrobeCatalog.filterCategories[i],
                                  onTap: () => vm.setCategory(
                                    WardrobeCatalog.filterCategories[i],
                                  ),
                                ),
                                if (i <
                                    WardrobeCatalog.filterCategories.length - 1)
                                  const SizedBox(width: 8),
                              ],
                            ],
                          ),
                        ),
                      ),
                      if (vm.isLoading)
                        const SliverToBoxAdapter(child: GarmentShimmerGrid())
                      else if (filtered.isEmpty)
                        SliverFillRemaining(
                          hasScrollBody: false,
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(24, 36, 24, 140),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Semantics(
                                  header: true,
                                  child: Text(
                                    'Không tìm thấy món đồ phù hợp',
                                    style: textTheme.headlineMedium,
                                    textAlign: TextAlign.center,
                                  ),
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  'Hãy thử đổi từ khóa hoặc chọn lại danh mục khác.',
                                  style: textTheme.bodyMedium?.copyWith(
                                    color: colors.warmUmber,
                                  ),
                                  textAlign: TextAlign.center,
                                ),
                                const SizedBox(height: 16),
                                TactileButton(
                                  label: 'Xóa bộ lọc',
                                  variant: ClosetButtonVariant.secondary,
                                  onPressed: () {
                                    _searchController.clear();
                                    vm.resetFilters();
                                  },
                                ),
                              ],
                            ),
                          ),
                        )
                      else
                        SliverPadding(
                          padding: const EdgeInsets.fromLTRB(20, 8, 20, 152),
                          sliver: SliverToBoxAdapter(
                            child: _MoodboardTwoColumnGrid(
                              items: filtered,
                              onOpenItem: (item) =>
                                  context.push('/closet/item/${item.id}'),
                              onToggleFavorite: vm.toggleFavorite,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            right: 20,
            bottom: bottomPadding + 100,
            child: FocusTraversalOrder(
              order: const NumericFocusOrder(2),
              child: ExcludeSemantics(
                excluding: !_fabVisible,
                child: Focus(
                  canRequestFocus: _fabVisible,
                  descendantsAreFocusable: _fabVisible,
                  skipTraversal: !_fabVisible,
                  child: IgnorePointer(
                    ignoring: !_fabVisible,
                    child: AnimatedSlide(
                      offset: _fabVisible ? Offset.zero : const Offset(0, 1.4),
                      duration: disableAnimations
                          ? Duration.zero
                          : const Duration(milliseconds: 200),
                      curve: Curves.easeOutCubic,
                      child: AnimatedOpacity(
                        opacity: _fabVisible ? 1 : 0,
                        duration: disableAnimations
                            ? Duration.zero
                            : const Duration(milliseconds: 180),
                        child: _AddGarmentFab(onPressed: _openAddGarment),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _WalkinTopBar extends StatelessWidget {
  const _WalkinTopBar({
    required this.weatherPill,
    required this.hasSampleItems,
    required this.isMutating,
    required this.greetingName,
    required this.photoUrl,
    required this.onRefreshWeather,
    required this.onClearSamples,
    required this.onOpenSearch,
    required this.onAccountTap,
  });

  final String? weatherPill;
  final bool hasSampleItems;
  final bool isMutating;
  final String greetingName;
  final String? photoUrl;
  final VoidCallback onRefreshWeather;
  final VoidCallback onClearSamples;
  final VoidCallback onOpenSearch;
  final VoidCallback onAccountTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;

    return Row(
      children: [
        if (weatherPill != null)
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: Semantics(
                button: true,
                label: 'Thời tiết $weatherPill, chạm để cập nhật',
                child: Material(
                  color: colors.canvas,
                  shape: StadiumBorder(
                    side: BorderSide(color: colors.hairlineSand),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: onRefreshWeather,
                    child: ExcludeSemantics(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 48),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.wb_sunny_outlined,
                                size: 16,
                                color: colors.deepTerracottaInk,
                              ),
                              const SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  weatherPill!,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: ClosetTypography.tabular(
                                    textTheme.labelMedium,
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
            ),
          )
        else
          const Spacer(),
        if (hasSampleItems) ...[
          Semantics(
            button: true,
            enabled: !isMutating,
            child: Material(
              key: const Key('clear_sample_button'),
              color: colors.terracottaWash,
              shape: StadiumBorder(
                side: BorderSide(
                  color: colors.terracotta.withValues(alpha: 0.45),
                ),
              ),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: isMutating ? null : onClearSamples,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Center(
                      child: Text(
                        'Đồ mẫu · Xóa',
                        style: textTheme.labelMedium?.copyWith(
                          color: colors.deepTerracottaInk,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 4),
        ],
        IconButton(
          key: const Key('closet_search_toggle_button'),
          tooltip: 'Tìm kiếm và xem toàn bộ tủ',
          onPressed: onOpenSearch,
          icon: Icon(Icons.search_rounded, color: colors.charcoalInk),
        ),
        _AccountAvatarButton(
          greetingName: greetingName,
          photoUrl: photoUrl,
          onTap: onAccountTap,
        ),
      ],
    );
  }
}

class _AccountAvatarButton extends StatelessWidget {
  const _AccountAvatarButton({
    required this.greetingName,
    required this.photoUrl,
    required this.onTap,
  });

  final String greetingName;
  final String? photoUrl;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;

    return Semantics(
      button: true,
      label: 'Tài khoản',
      child: Tooltip(
        message: 'Tài khoản',
        excludeFromSemantics: true,
        child: InkResponse(
          key: const Key('account_avatar_button'),
          onTap: onTap,
          radius: 24,
          child: ExcludeSemantics(
            child: SizedBox(
              width: 48,
              height: 48,
              child: Center(
                child: CircleAvatar(
                  radius: 18,
                  backgroundColor: colors.softStone,
                  backgroundImage: photoUrl != null && photoUrl!.isNotEmpty
                      ? NetworkImage(photoUrl!)
                      : null,
                  child: photoUrl == null || photoUrl!.isEmpty
                      ? Text(
                          greetingName.isNotEmpty
                              ? greetingName[0].toUpperCase()
                              : 'C',
                          style: textTheme.labelLarge,
                        )
                      : null,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _QuickJumpCategoryStrip extends StatelessWidget {
  const _QuickJumpCategoryStrip({
    required this.activeIndex,
    required this.groupedItems,
    required this.onSelect,
  });

  final int activeIndex;
  final Map<String, List<GarmentItem>> groupedItems;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);

    Widget buildButton(int i) {
      final spec = AtelierCabinetCatalog.cabinets[i];
      final isActive = i == activeIndex;
      final count = groupedItems[spec.category]?.length ?? 0;

      return Semantics(
        selected: isActive,
        button: true,
        label: '${spec.label}, $count món',
        child: Tooltip(
          message: spec.label,
          child: Material(
            key: Key('quick_jump_${spec.category}'),
            type: MaterialType.transparency,
            child: InkWell(
              onTap: () => onSelect(i),
              borderRadius: BorderRadius.circular(14),
              child: ExcludeSemantics(
                child: SizedBox(
                  width: 48,
                  height: 52,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      AnimatedContainer(
                        duration: disableAnimations
                            ? Duration.zero
                            : const Duration(milliseconds: 180),
                        width: 38,
                        height: 38,
                        decoration: BoxDecoration(
                          color: isActive
                              ? colors.terracotta
                              : Colors.transparent,
                          shape: BoxShape.circle,
                        ),
                        child: Center(
                          child: AtelierCategoryGlyph(
                            category: spec.category,
                            color: isActive ? colors.canvas : colors.warmUmber,
                            size: 20,
                          ),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Container(
                        width: 5,
                        height: 5,
                        decoration: BoxDecoration(
                          color: isActive
                              ? colors.terracotta
                              : colors.hairlineSand,
                          shape: BoxShape.circle,
                        ),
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

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 336) {
          return SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (var i = 0; i < AtelierCabinetCatalog.cabinets.length; i++)
                  buildButton(i),
              ],
            ),
          );
        }
        return Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            for (var i = 0; i < AtelierCabinetCatalog.cabinets.length; i++)
              buildButton(i),
          ],
        );
      },
    );
  }
}

class _AddGarmentFab extends StatelessWidget {
  const _AddGarmentFab({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    return Semantics(
      button: true,
      label: 'Thêm món đồ mới',
      child: Tooltip(
        message: 'Thêm món đồ mới',
        child: Container(
          width: 56,
          height: 56,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            boxShadow: [
              BoxShadow(
                color: colors.charcoalInk.withValues(alpha: 0.16),
                blurRadius: 16,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Material(
            key: const Key('closet_add_fab'),
            color: colors.terracotta,
            shape: const CircleBorder(),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: onPressed,
              child: ExcludeSemantics(
                child: Center(
                  child: Icon(
                    Icons.add_rounded,
                    size: 26,
                    color: colors.canvas,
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

class _OakFloorPainter extends CustomPainter {
  const _OakFloorPainter({
    required this.plankColor,
    required this.baseboardColor,
    required this.inkColor,
  });

  final Color plankColor;
  final Color baseboardColor;
  final Color inkColor;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(
      Rect.fromLTWH(0, 0, size.width, 8),
      Paint()..color = baseboardColor,
    );
    canvas.drawRect(
      Rect.fromLTWH(0, 8, size.width, size.height - 8),
      Paint()..color = plankColor,
    );
    final linePaint = Paint()
      ..color = inkColor.withValues(alpha: 0.35)
      ..strokeWidth = 1;
    canvas.drawLine(const Offset(0, 8), Offset(size.width, 8), linePaint);
    canvas.drawLine(
      Offset(0, size.height * 0.62),
      Offset(size.width, size.height * 0.62),
      linePaint,
    );
  }

  @override
  bool shouldRepaint(_OakFloorPainter oldDelegate) => false;
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.message, required this.onDismiss});

  final String message;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;

    return Semantics(
      container: true,
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
        decoration: BoxDecoration(
          color: colors.crimsonContainer,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            Icon(Icons.error_outline_rounded, size: 18, color: colors.crimson),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                message,
                style: textTheme.bodySmall?.copyWith(color: colors.crimson),
              ),
            ),
            if (kAllowServerUrlOverride &&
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
              tooltip: 'Đóng thông báo lỗi',
              onPressed: onDismiss,
              icon: Icon(Icons.close_rounded, size: 18, color: colors.crimson),
            ),
          ],
        ),
      ),
    );
  }
}

class _CategoryChip extends StatelessWidget {
  const _CategoryChip({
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

    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: selected ? colors.espressoBlack : colors.warmPebble,
        shape: const StadiumBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: Center(
                child: Text(
                  label,
                  style: textTheme.labelMedium?.copyWith(
                    color: selected ? colors.canvas : colors.charcoalInk,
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

class _EmptyWardrobeState extends StatelessWidget {
  const _EmptyWardrobeState({
    required this.isBusy,
    required this.onAddFirst,
    this.onSeedSample,
  });

  final bool isBusy;
  final VoidCallback onAddFirst;
  final VoidCallback? onSeedSample;

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Container(
        key: const Key('empty_wardrobe_card'),
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
        decoration: BoxDecoration(
          color: colors.canvas.withValues(alpha: 0.96),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: colors.hairlineSand),
          boxShadow: [
            BoxShadow(
              color: colors.charcoalInk.withValues(alpha: 0.08),
              blurRadius: 18,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Semantics(
              header: true,
              child: Text(
                'Tủ đồ của bạn đang trống',
                style: textTheme.headlineMedium,
                textAlign: TextAlign.center,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Thêm món đầu tiên hoặc chọn nhanh tủ đồ mẫu Nam / Nữ.',
              style: textTheme.bodySmall?.copyWith(color: colors.warmUmber),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 12),
            TactileButton(
              key: const Key('empty_add_garment_button'),
              label: 'Chụp / Thêm món đầu tiên',
              icon: const Icon(Icons.add_a_photo_outlined),
              variant: ClosetButtonVariant.primary,
              expanded: true,
              onPressed: isBusy ? null : onAddFirst,
            ),
            if (onSeedSample != null) ...[
              const SizedBox(height: 8),
              TactileButton(
                key: const Key('empty_seed_sample_button'),
                label: 'Dùng thử với tủ đồ mẫu',
                icon: const Icon(Icons.auto_awesome_outlined),
                variant: ClosetButtonVariant.secondary,
                expanded: true,
                onPressed: isBusy ? null : onSeedSample,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _MoodboardTwoColumnGrid extends StatelessWidget {
  const _MoodboardTwoColumnGrid({
    required this.items,
    required this.onOpenItem,
    required this.onToggleFavorite,
  });

  final List<GarmentItem> items;
  final ValueChanged<GarmentItem> onOpenItem;
  final ValueChanged<GarmentItem> onToggleFavorite;

  @override
  Widget build(BuildContext context) {
    final left = <(int, GarmentItem)>[];
    final right = <(int, GarmentItem)>[];
    for (var i = 0; i < items.length; i++) {
      if (i.isEven) {
        left.add((i, items[i]));
      } else {
        right.add((i, items[i]));
      }
    }

    Widget buildOrderedCard(int index, GarmentItem item) {
      return FocusTraversalOrder(
        order: NumericFocusOrder(index.toDouble()),
        child: Semantics(
          sortKey: OrdinalSortKey(index.toDouble()),
          child: GarmentCard(
            item: item,
            onTap: () => onOpenItem(item),
            onToggleFavorite: () => onToggleFavorite(item),
          ),
        ),
      );
    }

    return Semantics(
      explicitChildNodes: true,
      child: FocusTraversalGroup(
        policy: OrderedTraversalPolicy(),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                children: [
                  for (var i = 0; i < left.length; i++) ...[
                    buildOrderedCard(left[i].$1, left[i].$2),
                    if (i < left.length - 1) const SizedBox(height: 14),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(top: 14),
                child: Column(
                  children: [
                    for (var i = 0; i < right.length; i++) ...[
                      buildOrderedCard(right[i].$1, right[i].$2),
                      if (i < right.length - 1) const SizedBox(height: 14),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
