import 'package:flutter/material.dart';

import '../../../../domain/models/fashion_ai_models.dart';
import '../../../../domain/models/garment_item.dart';
import '../../../../domain/models/wardrobe_catalog.dart';
import '../../../core/theme/closet_colors.dart';
import '../../closet/widgets/garment_card.dart';

/// Bộ chọn món ghim làm tâm điểm phối đồ (tối đa 2 món).
class AnchorItemPicker extends StatelessWidget {
  const AnchorItemPicker({
    super.key,
    required this.items,
    required this.selectedIds,
    required this.onChanged,
    this.compact = false,
    this.label = 'Ghim món muốn mặc (tối đa 2)',
  });

  final List<GarmentItem> items;
  final List<String> selectedIds;
  final ValueChanged<List<String>> onChanged;
  final bool compact;
  final String label;

  static const int maxAnchors = 2;

  Future<void> _openPicker(BuildContext context) async {
    final eligible = items
        .where((item) => isEmbeddableCategory(item.category))
        .toList(growable: false);
    if (eligible.isEmpty) return;

    final next = await showModalBottomSheet<List<String>>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _AnchorPickerSheet(
        items: eligible,
        initialSelected: selectedIds,
      ),
    );
    if (next != null) {
      onChanged(next);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;
    final byId = {for (final item in items) item.id: item};
    final selectedItems = [
      for (final id in selectedIds)
        if (byId[id] != null) byId[id]!,
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!compact) ...[
          Text(label, style: textTheme.labelLarge),
          const SizedBox(height: 6),
        ],
        Wrap(
          spacing: 6,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            for (final item in selectedItems)
              InputChip(
                avatar: SizedBox(
                  width: 22,
                  height: 22,
                  child: ClipOval(
                    child: GarmentImage(item: item, cacheWidth: 80),
                  ),
                ),
                label: Text(
                  item.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                deleteButtonTooltipMessage: 'Bỏ ghim ${item.name}',
                onDeleted: () => onChanged(
                  selectedIds.where((id) => id != item.id).toList(),
                ),
              ),
            ActionChip(
              avatar: Icon(
                Icons.push_pin_outlined,
                size: 16,
                color: colors.deepTerracottaInk,
              ),
              label: Text(
                selectedItems.isEmpty
                    ? (compact ? 'Ghim món' : 'Chọn món ghim')
                    : 'Đổi món (${selectedItems.length}/$maxAnchors)',
              ),
              tooltip: 'Chọn tối đa $maxAnchors món muốn mặc',
              onPressed: items.any((e) => isEmbeddableCategory(e.category))
                  ? () => _openPicker(context)
                  : null,
            ),
          ],
        ),
      ],
    );
  }
}

class _AnchorPickerSheet extends StatefulWidget {
  const _AnchorPickerSheet({
    required this.items,
    required this.initialSelected,
  });

  final List<GarmentItem> items;
  final List<String> initialSelected;

  @override
  State<_AnchorPickerSheet> createState() => _AnchorPickerSheetState();
}

class _AnchorPickerSheetState extends State<_AnchorPickerSheet> {
  final TextEditingController _search = TextEditingController();
  late List<String> _selected;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _selected = widget.initialSelected.take(AnchorItemPicker.maxAnchors).toList();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _toggle(String id) {
    setState(() {
      if (_selected.remove(id)) return;
      if (_selected.length >= AnchorItemPicker.maxAnchors) {
        _selected.removeAt(0);
      }
      _selected.add(id);
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;
    final q = _query.trim().toLowerCase();
    final filtered = q.isEmpty
        ? widget.items
        : widget.items
            .where((e) => e.name.toLowerCase().contains(q))
            .toList(growable: false);

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * 0.68,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 10),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Semantics(
                            header: true,
                            child: Text(
                              'Ghim món muốn mặc',
                              style: textTheme.headlineMedium,
                            ),
                          ),
                          Text(
                            'Chọn tối đa ${AnchorItemPicker.maxAnchors} món (${_selected.length}/${AnchorItemPicker.maxAnchors})',
                            style: textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    FilledButton(
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(72, 48),
                      ),
                      onPressed: () => Navigator.of(context).pop(_selected),
                      child: const Text('Xong'),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
                child: TextField(
                  controller: _search,
                  onChanged: (v) => setState(() => _query = v),
                  decoration: InputDecoration(
                    prefixIcon: const Icon(Icons.search_rounded),
                    hintText: 'Tìm theo tên món đồ...',
                    suffixIcon: _query.isNotEmpty
                        ? IconButton(
                            tooltip: 'Xóa tìm kiếm',
                            icon: const Icon(Icons.close_rounded),
                            onPressed: () {
                              _search.clear();
                              setState(() => _query = '');
                            },
                          )
                        : null,
                  ),
                ),
              ),
              Expanded(
                child: filtered.isEmpty
                    ? Center(
                        child: Text(
                          'Không tìm thấy món phù hợp.',
                          style: textTheme.bodyMedium,
                        ),
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
                        itemCount: filtered.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 6),
                        itemBuilder: (_, index) {
                          final item = filtered[index];
                          final picked = _selected.contains(item.id);
                          return ListTile(
                            minTileHeight: 56,
                            selected: picked,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                              side: BorderSide(
                                color: picked
                                    ? colors.terracotta
                                    : colors.hairlineSand,
                              ),
                            ),
                            tileColor:
                                picked ? colors.terracottaWash : colors.canvas,
                            leading: ClipRRect(
                              borderRadius: BorderRadius.circular(10),
                              child: SizedBox(
                                width: 44,
                                height: 44,
                                child: GarmentImage(item: item, cacheWidth: 120),
                              ),
                            ),
                            title: Text(
                              item.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: Text(
                              WardrobeCatalog.categoryLabel(item.category),
                              style: textTheme.bodySmall,
                            ),
                            trailing: ExcludeSemantics(
                              child: Icon(
                                picked
                                    ? Icons.check_circle_rounded
                                    : Icons.add_circle_outline_rounded,
                                color: picked
                                    ? colors.deepTerracottaInk
                                    : colors.warmUmber,
                              ),
                            ),
                            onTap: () => _toggle(item.id),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
