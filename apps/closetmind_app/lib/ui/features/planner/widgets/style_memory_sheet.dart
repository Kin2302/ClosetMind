import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../domain/models/garment_item.dart';
import '../../../../domain/models/planner_models.dart';
import '../../../../domain/models/wardrobe_catalog.dart';
import '../../../core/theme/closet_colors.dart';
import '../../../core/widgets/tactile_button.dart';
import '../view_models/planner_view_model.dart';

/// Sheet "Gu thời trang": minh bạch hóa dữ liệu Style Memory gửi lên AI.
class StyleMemorySheet extends StatefulWidget {
  const StyleMemorySheet({super.key});

  @override
  State<StyleMemorySheet> createState() => _StyleMemorySheetState();
}

class _StyleMemorySheetState extends State<StyleMemorySheet> {
  final _tagController = TextEditingController();

  @override
  void dispose() {
    _tagController.dispose();
    super.dispose();
  }

  Future<void> _pickAvoided(PlannerViewModel vm) async {
    final candidates = vm.items.where((e) => !vm.memory.avoidedItemIds.contains(e.id)).toList();
    final picked = await showDialog<GarmentItem>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Hạn chế gợi ý món nào?'),
        content: candidates.isEmpty
            ? const Text('Tất cả món trong tủ đã nằm trong danh sách hạn chế.')
            : ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 360),
                child: SizedBox(
                  width: double.maxFinite,
                  child: ListView(
                    shrinkWrap: true,
                    children: [
                      for (final item in candidates)
                        ListTile(
                          title: Text(item.name),
                          subtitle: Text(WardrobeCatalog.categoryLabel(item.category)),
                          onTap: () => Navigator.of(dialogContext).pop(item),
                        ),
                    ],
                  ),
                ),
              ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Đóng'),
          ),
        ],
      ),
    );
    if (picked != null) await vm.setAvoided(picked.id, true);
  }

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<PlannerViewModel>();
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;
    final memory = vm.memory;
    final byId = vm.itemsById;
    final liked = [
      for (final ids in memory.likedOutfits)
        if (ids.every(byId.containsKey)) ids,
    ];
    final avoided = [
      for (final id in memory.avoidedItemIds)
        if (byId[id] != null) byId[id]!,
    ];

    Widget section(String title, Widget child) => Padding(
      padding: const EdgeInsets.only(top: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(header: true, child: Text(title, style: textTheme.titleMedium)),
          const SizedBox(height: 8),
          child,
        ],
      ),
    );

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(header: true, child: Text('Gu thời trang', style: textTheme.headlineMedium)),
              const SizedBox(height: 4),
              Text(
                'Đây là những gì AI nhớ về bạn. Bạn có thể chỉnh hoặc xóa bất cứ lúc nào.',
                style: textTheme.bodySmall,
              ),
              section(
                'Gu giới tính',
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    for (final entry in PlannerCatalog.genderPreferences.entries)
                      ChoiceChip(
                        key: Key('gender_pref_chip_${entry.key}'),
                        label: Text(entry.value),
                        selected: memory.genderPreference == entry.key,
                        onSelected: (_) => vm.setGenderPreference(entry.key),
                      ),
                  ],
                ),
              ),
              section(
                'Bộ đã thích (${liked.length}/${StyleMemory.maxLikedOutfits})',
                liked.isEmpty
                    ? Text('Chưa có bộ nào. Bấm "Thích bộ này" ở lịch hoặc Phối nhanh.', style: textTheme.bodySmall)
                    : Column(
                        children: [
                          for (final ids in liked)
                            Builder(
                              builder: (_) {
                                final outfitName = ids.map((id) => byId[id]!.name).join(' · ');
                                return ListTile(
                                  contentPadding: EdgeInsets.zero,
                                  title: Text(
                                    outfitName,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  trailing: IconButton(
                                    tooltip: 'Xóa bộ đã thích: $outfitName',
                                    icon: const Icon(Icons.delete_outline),
                                    onPressed: () => vm.removeLiked(ids),
                                  ),
                                );
                              },
                            ),
                        ],
                      ),
              ),
              section(
                'Màu yêu thích (${memory.preferredColors.length}/${StyleMemory.maxColors})',
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    for (final code in WardrobeCatalog.colorLabels.keys.where((c) => c != 'other'))
                      FilterChip(
                        avatar: Container(
                          width: 14,
                          height: 14,
                          decoration: BoxDecoration(
                            color: WardrobeCatalog.colorSwatch(code),
                            shape: BoxShape.circle,
                            border: Border.all(color: colors.hairlineSand),
                          ),
                        ),
                        label: Text(WardrobeCatalog.colorLabel(code)),
                        selected: memory.preferredColors.contains(code),
                        onSelected: (_) => vm.toggleColor(code),
                      ),
                  ],
                ),
              ),
              section(
                'Phong cách yêu thích (${memory.preferredStyleTags.length}/${StyleMemory.maxTags})',
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      children: [
                        for (final tag in memory.preferredStyleTags)
                          ActionChip(
                            avatar: const Icon(Icons.close_rounded, size: 16),
                            label: Text(tag),
                            tooltip: 'Xóa phong cách $tag',
                            onPressed: () => vm.removeStyleTag(tag),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _tagController,
                      maxLength: StyleMemory.maxTagLength,
                      textInputAction: TextInputAction.done,
                      decoration: InputDecoration(
                        labelText: 'Thêm phong cách',
                        hintText: 'Ví dụ: Tối giản',
                        counterText: '',
                        suffixIcon: IconButton(
                          tooltip: 'Thêm phong cách',
                          icon: const Icon(Icons.add_rounded),
                          onPressed: () {
                            vm.addStyleTag(_tagController.text);
                            _tagController.clear();
                          },
                        ),
                      ),
                      onSubmitted: (value) {
                        vm.addStyleTag(value);
                        _tagController.clear();
                      },
                    ),
                  ],
                ),
              ),
              section(
                'Hạn chế gợi ý (${avoided.length}/${StyleMemory.maxAvoided})',
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (avoided.isEmpty)
                      Text('AI có thể dùng mọi món trong tủ.', style: textTheme.bodySmall)
                    else
                      Wrap(
                        spacing: 8,
                        children: [
                          for (final item in avoided)
                            ActionChip(
                              avatar: const Icon(Icons.close_rounded, size: 16),
                              label: Text(item.name),
                              tooltip: 'Bỏ hạn chế ${item.name}',
                              onPressed: () => vm.setAvoided(item.id, false),
                            ),
                        ],
                      ),
                    const SizedBox(height: 8),
                    TactileButton(
                      label: 'Thêm món hạn chế',
                      icon: const Icon(Icons.block_outlined),
                      variant: ClosetButtonVariant.secondary,
                      onPressed: vm.items.isEmpty ? null : () => _pickAvoided(vm),
                    ),
                  ],
                ),
              ),
              if (vm.errorMessage != null) ...[
                const SizedBox(height: 12),
                Semantics(
                  container: true,
                  liveRegion: true,
                  child: Text(
                    vm.errorMessage!,
                    style: textTheme.bodyMedium?.copyWith(color: colors.crimson),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
