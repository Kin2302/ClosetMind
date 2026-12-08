import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../domain/models/planner_models.dart';
import '../../../../domain/models/wardrobe_catalog.dart';
import '../../../core/theme/closet_colors.dart';
import '../../../core/widgets/tactile_button.dart';
import '../view_models/planner_view_model.dart';
import 'anchor_item_picker.dart';
import 'outfit_editorial_card.dart';

/// Sheet "Phối nhanh hôm nay": AI hiểu mong muốn → người dùng xác nhận → gợi ý ≤3 bộ.
class QuickSuggestionSheet extends StatefulWidget {
  const QuickSuggestionSheet({super.key});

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
    final hasText = vm.quickPreferences.trim().isNotEmpty;
    final analysis = vm.analysis;
    final confirmed = analysis != null && !analysis.needsClarification;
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
                'Nhập mong muốn bằng tiếng Việt, AI sẽ hiểu lại để bạn xác nhận trước khi phối.',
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
              if (analysis != null) ...[
                const SizedBox(height: 4),
                _AnalysisCard(analysis: analysis),
              ],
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
              if (vm.quickNotice != null) ...[
                const SizedBox(height: 10),
                Semantics(
                  container: true,
                  liveRegion: true,
                  child: Text(vm.quickNotice!, style: textTheme.bodySmall),
                ),
              ],
              const SizedBox(height: 14),
              if (!hasText || confirmed)
                TactileButton(
                  key: const Key('quick_suggest_button'),
                  label: vm.quickOutfits.isEmpty ? 'Phối cho tôi' : 'Gợi ý bộ khác',
                  icon: const Icon(Icons.auto_awesome_outlined),
                  variant: ClosetButtonVariant.aiAccent,
                  expanded: true,
                  isLoading: vm.isQuickBusy,
                  onPressed: () => vm.suggestQuick(more: vm.quickOutfits.isNotEmpty),
                )
              else
                TactileButton(
                  key: const Key('quick_analyze_button'),
                  label: 'Phân tích mong muốn',
                  icon: const Icon(Icons.psychology_alt_outlined),
                  variant: ClosetButtonVariant.aiAccent,
                  expanded: true,
                  isLoading: vm.isQuickBusy,
                  onPressed: vm.analyzeQuick,
                ),
              for (final look in vm.quickOutfits) ...[
                const SizedBox(height: 16),
                OutfitEditorialCard(look: look, itemsById: byId),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    TactileButton(
                      label: vm.isLiked(look.itemIds) ? 'Bỏ thích' : 'Thích bộ này',
                      icon: Icon(
                        vm.isLiked(look.itemIds)
                            ? Icons.favorite_rounded
                            : Icons.favorite_border_rounded,
                      ),
                      variant: ClosetButtonVariant.secondary,
                      onPressed: () => vm.toggleLike(look.itemIds),
                    ),
                    TactileButton(
                      label: vm.isQuickWorn(look) ? 'Đã ghi nhận' : 'Đã mặc hôm nay',
                      icon: const Icon(Icons.check_rounded),
                      variant: ClosetButtonVariant.secondary,
                      isLoading: vm.isMutating,
                      onPressed: vm.isQuickWorn(look) ? null : () => vm.markQuickWorn(look),
                    ),
                    if (plan != null)
                      TactileButton(
                        label: 'Dùng cho ngày đang chọn',
                        icon: const Icon(Icons.event_available_outlined),
                        variant: ClosetButtonVariant.ghost,
                        onPressed: () async {
                          await vm.applyQuickToSelectedDay(look);
                          if (context.mounted) Navigator.of(context).pop();
                        },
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
}

class _AnalysisCard extends StatelessWidget {
  const _AnalysisCard({required this.analysis});

  final PreferenceAnalysis analysis;

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;
    final needs = analysis.needsClarification;
    final lines = [...analysis.conditions, ...analysis.issues];

    return Semantics(
      container: true,
      liveRegion: true,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: needs ? colors.crimsonContainer : colors.sageMist,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              needs ? 'Cần làm rõ thêm' : 'AI hiểu như sau — bạn xác nhận nhé',
              style: textTheme.labelLarge,
            ),
            const SizedBox(height: 6),
            for (final line in lines) Text('• $line', style: textTheme.bodyMedium),
            if (!needs && analysis.softPreferences.isNotEmpty)
              Text('• Ưu tiên mềm: ${analysis.softPreferences}', style: textTheme.bodyMedium),
            if (needs) ...[
              const SizedBox(height: 6),
              Text('Hãy chỉnh lại mong muốn rồi phân tích lại.', style: textTheme.bodySmall),
            ],
          ],
        ),
      ),
    );
  }
}
