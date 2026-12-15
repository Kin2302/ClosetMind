import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../../domain/models/wardrobe_catalog.dart';
import '../../../core/theme/closet_colors.dart';
import '../../../core/widgets/tactile_button.dart';
import '../view_models/planner_view_model.dart';
import 'anchor_item_picker.dart';
import 'fashion_ai_feedback.dart';
import 'outfit_editorial_card.dart';

/// Sheet "Phối nhanh hôm nay": gọi thẳng 1 bước qua Lõi AI → gợi ý ≤3 bộ.
class QuickSuggestionSheet extends StatefulWidget {
  const QuickSuggestionSheet({super.key, this.onTryOn});

  final ValueChanged<List<String>>? onTryOn;

  @override
  State<QuickSuggestionSheet> createState() => _QuickSuggestionSheetState();
}

class _QuickSuggestionSheetState extends State<QuickSuggestionSheet> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(
      text: context.read<PlannerViewModel>().quickPreferences,
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<PlannerViewModel>();
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;
    final byId = vm.itemsById;
    final plan = vm.plan;

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                header: true,
                child: Text('Phối nhanh hôm nay', style: textTheme.headlineMedium),
              ),
              const SizedBox(height: 4),
              Text(
                'Chọn dịp mặc và nhập mong muốn riêng (nếu có), AI sẽ phối ngay bộ đồ phù hợp.',
                style: textTheme.bodySmall,
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  for (final entry in WardrobeCatalog.occasionLabels.entries)
                    ChoiceChip(
                      label: Text(entry.value),
                      selected: vm.quickOccasion == entry.key,
                      onSelected: (_) => vm.setQuickOccasion(entry.key),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              AnchorItemPicker(
                items: vm.items,
                selectedIds: vm.quickAnchorItemIds,
                label: 'Ghim món muốn mặc (tối đa 2)',
                onChanged: (next) {
                  vm.clearQuickAnchorItems();
                  for (final id in next) {
                    vm.toggleQuickAnchorItem(id);
                  }
                },
              ),
              const SizedBox(height: 12),
              TextField(
                key: const Key('quick_preferences_field'),
                controller: _controller,
                onChanged: vm.setQuickPreferences,
                maxLength: 500,
                minLines: 2,
                maxLines: 4,
                decoration: const InputDecoration(
                  labelText: 'Mong muốn (không bắt buộc)',
                  hintText: 'Ví dụ: trời nóng, không mặc áo đen',
                ),
              ),
              if (vm.quickError != null) ...[
                const SizedBox(height: 10),
                Semantics(
                  container: true,
                  liveRegion: true,
                  child: Text(
                    vm.quickError!,
                    style: textTheme.bodyMedium?.copyWith(color: colors.crimson),
                  ),
                ),
              ],
              if (vm.quickNotice != null && !vm.quickExhausted) ...[
                const SizedBox(height: 10),
                Semantics(
                  container: true,
                  liveRegion: true,
                  child: Text(vm.quickNotice!, style: textTheme.bodySmall),
                ),
              ],
              if (!vm.quickExhausted) ...[
                const SizedBox(height: 14),
                TactileButton(
                  key: const Key('quick_suggest_button'),
                  label: vm.quickOutfits.isEmpty
                      ? 'Phối cho tôi'
                      : 'Gợi ý bộ khác',
                  icon: const Icon(Icons.auto_awesome_outlined),
                  variant: ClosetButtonVariant.aiAccent,
                  expanded: true,
                  isLoading: vm.isQuickBusy,
                  onPressed: () =>
                      vm.suggestQuick(more: vm.quickOutfits.isNotEmpty),
                ),
              ],
              if (vm.quickUnderstood.isNotEmpty) ...[
                const SizedBox(height: 14),
                AiUnderstoodBar(items: vm.quickUnderstood),
              ],
              if (vm.quickExhausted) ...[
                const SizedBox(height: 14),
                ExhaustedRotationBanner(
                  message: vm.quickNotice,
                  busy: vm.isQuickBusy,
                  onReset: () => vm.suggestQuick(more: false),
                ),
              ],
              for (var i = 0; i < vm.quickOutfits.length; i++) ...[
                const SizedBox(height: 16),
                OutfitEditorialCard(
                  look: vm.quickOutfits[i],
                  itemsById: byId,
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    TactileButton(
                      label: vm.isLiked(vm.quickOutfits[i].itemIds)
                          ? 'Bỏ thích'
                          : 'Thích bộ này',
                      icon: Icon(
                        vm.isLiked(vm.quickOutfits[i].itemIds)
                            ? Icons.favorite_rounded
                            : Icons.favorite_border_rounded,
                      ),
                      variant: ClosetButtonVariant.secondary,
                      onPressed: () =>
                          vm.toggleLike(vm.quickOutfits[i].itemIds),
                    ),
                    TactileButton(
                      label: vm.isQuickWorn(vm.quickOutfits[i])
                          ? 'Đã ghi nhận'
                          : 'Đã mặc hôm nay',
                      icon: const Icon(Icons.check_rounded),
                      variant: ClosetButtonVariant.secondary,
                      isLoading: vm.isMutating,
                      onPressed: vm.isQuickWorn(vm.quickOutfits[i])
                          ? null
                          : () => vm.markQuickWorn(vm.quickOutfits[i]),
                    ),
                    if (widget.onTryOn != null)
                      TactileButton(
                        key: Key('quick_try_on_button_$i'),
                        label: 'Thử AI',
                        icon: const Icon(Icons.checkroom_outlined),
                        variant: ClosetButtonVariant.secondary,
                        onPressed: () {
                          final itemIds = vm.quickOutfits[i].itemIds;
                          Navigator.of(context).pop();
                          widget.onTryOn!(itemIds);
                        },
                      ),
                    if (plan != null)
                      TactileButton(
                        label: 'Dùng cho ngày đang chọn',
                        icon: const Icon(Icons.event_available_outlined),
                        variant: ClosetButtonVariant.ghost,
                        onPressed: () async {
                          await vm.applyQuickToSelectedDay(vm.quickOutfits[i]);
                          if (context.mounted) Navigator.of(context).pop();
                        },
                      ),
                  ],
                ),
              ],
              if (vm.quickMissingItems.isNotEmpty) ...[
                const SizedBox(height: 16),
                MissingItemsCard(
                  items: vm.quickMissingItems,
                  onAddMissingItem: (category) {
                    final router = GoRouter.maybeOf(context);
                    Navigator.of(context).pop();
                    router?.push('/closet/add?category=$category');
                  },
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
