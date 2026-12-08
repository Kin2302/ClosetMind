import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:go_router/go_router.dart';

import '../../../../domain/models/garment_item.dart';
import '../../../../domain/models/wardrobe_catalog.dart';
import '../../../core/theme/closet_colors.dart';
import '../../../core/widgets/garment_shimmer.dart';
import '../../../core/widgets/tactile_button.dart';
import '../../auth/view_models/auth_view_model.dart';
import '../view_models/closet_view_model.dart';
import 'closet_walkin_chrome.dart';
import 'garment_card.dart';

class ClosetSearchGridView extends StatelessWidget {
  const ClosetSearchGridView({
    super.key,
    required this.authVm,
    required this.vm,
    required this.searchController,
    required this.fabVisible,
    required this.onFabVisibilityChanged,
    required this.onExitSearch,
    required this.onAccountTap,
    required this.onAddGarment,
  });

  final AuthViewModel authVm;
  final ClosetViewModel vm;
  final TextEditingController searchController;
  final bool fabVisible;
  final ValueChanged<bool> onFabVisibilityChanged;
  final VoidCallback onExitSearch;
  final VoidCallback onAccountTap;
  final VoidCallback onAddGarment;

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;
    final filtered = vm.filteredItems;
    final bottomPadding = MediaQuery.paddingOf(context).bottom;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);

    return FocusTraversalGroup(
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
                        fabVisible) {
                      onFabVisibilityChanged(false);
                    } else if ((notification.direction ==
                                ScrollDirection.forward ||
                            notification.metrics.pixels <= 16) &&
                        !fabVisible) {
                      onFabVisibilityChanged(true);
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
                                    onPressed: onExitSearch,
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
                                  ClosetAccountAvatarButton(
                                    greetingName:
                                        authVm.user?.greetingName ?? 'bạn',
                                    photoUrl: authVm.user?.photoUrl,
                                    onTap: onAccountTap,
                                  ),
                                ],
                              ),
                              if (vm.errorMessage != null) ...[
                                const SizedBox(height: 8),
                                ClosetErrorBanner(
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
                                  controller: searchController,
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
                                              searchController.clear();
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
                                    searchController.clear();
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
                excluding: !fabVisible,
                child: Focus(
                  canRequestFocus: fabVisible,
                  descendantsAreFocusable: fabVisible,
                  skipTraversal: !fabVisible,
                  child: IgnorePointer(
                    ignoring: !fabVisible,
                    child: AnimatedSlide(
                      offset: fabVisible ? Offset.zero : const Offset(0, 1.4),
                      duration: disableAnimations
                          ? Duration.zero
                          : const Duration(milliseconds: 200),
                      curve: Curves.easeOutCubic,
                      child: AnimatedOpacity(
                        opacity: fabVisible ? 1 : 0,
                        duration: disableAnimations
                            ? Duration.zero
                            : const Duration(milliseconds: 180),
                        child: ClosetAddGarmentFab(onPressed: onAddGarment),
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
