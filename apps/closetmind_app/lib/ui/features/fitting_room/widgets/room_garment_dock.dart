import 'package:flutter/material.dart';

import '../../../../domain/models/fitting_room_models.dart';
import '../../../../domain/models/garment_item.dart';
import '../../../../domain/models/wardrobe_catalog.dart';
import '../../../core/theme/closet_colors.dart';
import '../../closet/widgets/garment_card.dart';

class DockDragPayload {
  const DockDragPayload.own(this.ownItem) : rackItem = null;
  const DockDragPayload.rack(this.rackItem) : ownItem = null;

  final GarmentItem? ownItem;
  final RoomGarmentSnapshot? rackItem;

  GarmentItem get displayGarment => ownItem ?? rackItem!.toTempGarmentItem();
}

enum _DockSource { myCloset, roomRack }

class RoomGarmentDock extends StatefulWidget {
  const RoomGarmentDock({
    super.key,
    required this.localItems,
    required this.rackItems,
    required this.canContributeFromOwnCloset,
    required this.isRoomOpen,
    required this.activeLookTitle,
    required this.onTapOwnItem,
    required this.onTapRackItem,
    required this.onClose,
  });

  final List<GarmentItem> localItems;
  final List<RoomGarmentSnapshot> rackItems;
  final bool canContributeFromOwnCloset;
  final bool isRoomOpen;
  final String activeLookTitle;
  final ValueChanged<GarmentItem> onTapOwnItem;
  final ValueChanged<RoomGarmentSnapshot> onTapRackItem;
  final VoidCallback onClose;

  @override
  State<RoomGarmentDock> createState() => _RoomGarmentDockState();
}

class _RoomGarmentDockState extends State<RoomGarmentDock> {
  _DockSource _source = _DockSource.myCloset;
  String _selectedCategory = WardrobeCatalog.allCategory;

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;
    final bottomPadding = MediaQuery.paddingOf(context).bottom;
    final textScale = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.8);

    final filteredOwn = widget.localItems
        .where(
          (e) =>
              _selectedCategory == WardrobeCatalog.allCategory ||
              e.category == _selectedCategory,
        )
        .toList(growable: false);
    final filteredRack = widget.rackItems
        .where(
          (e) =>
              _selectedCategory == WardrobeCatalog.allCategory ||
              e.category == _selectedCategory,
        )
        .toList(growable: false);

    final tileListHeight = 122.0 + (textScale - 1.0) * 32.0;

    return Material(
      color: colors.canvas,
      elevation: 10,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      clipBehavior: Clip.antiAlias,
      child: Container(
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: colors.hairlineSand)),
        ),
        padding: EdgeInsets.fromLTRB(16, 8, 16, 12 + bottomPadding),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: colors.hairlineSand,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Kéo thả lên bảng hoặc chạm để thêm vào ${widget.activeLookTitle}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.labelMedium?.copyWith(
                      color: colors.warmUmber,
                    ),
                  ),
                ),
                IconButton(
                  key: const Key('close_garment_dock_button'),
                  tooltip: 'Thu gọn khay đồ',
                  constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                  onPressed: widget.onClose,
                  icon: Icon(
                    Icons.keyboard_arrow_down_rounded,
                    color: colors.charcoalInk,
                  ),
                ),
              ],
            ),
            Row(
              children: [
                Expanded(
                  child: _DockSegmentTab(
                    key: const Key('tray_tab_mine'),
                    label: 'Tủ của tôi (${widget.localItems.length})',
                    selected: _source == _DockSource.myCloset,
                    onTap: () => setState(() => _source = _DockSource.myCloset),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _DockSegmentTab(
                    key: const Key('tray_tab_room'),
                    label: 'Đồ trong phòng (${widget.rackItems.length})',
                    selected: _source == _DockSource.roomRack,
                    onTap: () => setState(() => _source = _DockSource.roomRack),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            SizedBox(
              height: 48.0 + (textScale - 1.0) * 16.0,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: WardrobeCatalog.filterCategories.length,
                separatorBuilder: (_, _) => const SizedBox(width: 6),
                itemBuilder: (context, index) {
                  final cat = WardrobeCatalog.filterCategories[index];
                  return ChoiceChip(
                    key: Key('dock_cat_$cat'),
                    label: Text(WardrobeCatalog.categoryLabels[cat] ?? cat),
                    selected: _selectedCategory == cat,
                    onSelected: (_) => setState(() => _selectedCategory = cat),
                  );
                },
              ),
            ),
            const SizedBox(height: 8),
            if (_source == _DockSource.myCloset && !widget.canContributeFromOwnCloset)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 14),
                child: Text(
                  'Chủ phòng đang tắt quyền góp món mới. Bạn vẫn dùng được tab "Đồ trong phòng".',
                  textAlign: TextAlign.center,
                  style: textTheme.bodySmall?.copyWith(color: colors.warmUmber),
                ),
              )
            else if (_source == _DockSource.myCloset && filteredOwn.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 14),
                child: Text(
                  'Không có món đồ nào trong danh mục này.',
                  textAlign: TextAlign.center,
                  style: textTheme.bodySmall?.copyWith(color: colors.warmUmber),
                ),
              )
            else if (_source == _DockSource.roomRack && filteredRack.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 14),
                child: Text(
                  'Kệ đồ phòng đang trống. Hãy chọn từ "Tủ của tôi" để đưa lên.',
                  textAlign: TextAlign.center,
                  style: textTheme.bodySmall?.copyWith(color: colors.warmUmber),
                ),
              )
            else
              SizedBox(
                height: tileListHeight,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: _source == _DockSource.myCloset
                      ? filteredOwn.length
                      : filteredRack.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 10),
                  itemBuilder: (context, index) {
                    if (_source == _DockSource.myCloset) {
                      final item = filteredOwn[index];
                      final enabled =
                          widget.isRoomOpen && widget.canContributeFromOwnCloset;
                      return _DraggableDockTile(
                        key: Key('dock_own_${item.id}'),
                        garment: item,
                        subtitle: null,
                        payload: DockDragPayload.own(item),
                        enabled: enabled,
                        onTap: enabled ? () => widget.onTapOwnItem(item) : null,
                      );
                    }
                    final rack = filteredRack[index];
                    return _DraggableDockTile(
                      key: Key('dock_rack_${rack.entryId}'),
                      garment: rack.toTempGarmentItem(),
                      subtitle: rack.ownerName,
                      payload: DockDragPayload.rack(rack),
                      enabled: widget.isRoomOpen,
                      onTap: widget.isRoomOpen
                          ? () => widget.onTapRackItem(rack)
                          : null,
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _DockSegmentTab extends StatelessWidget {
  const _DockSegmentTab({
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
      button: true,
      selected: selected,
      label: label,
      child: Material(
        color: selected ? colors.espressoBlack : colors.softStone,
        shape: StadiumBorder(
          side: BorderSide(
            color: selected ? colors.espressoBlack : colors.hairlineSand,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ExcludeSemantics(
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.labelMedium?.copyWith(
                      color: selected ? colors.canvas : colors.charcoalInk,
                      fontWeight: FontWeight.w600,
                    ),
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

class _DraggableDockTile extends StatelessWidget {
  const _DraggableDockTile({
    super.key,
    required this.garment,
    required this.subtitle,
    required this.payload,
    required this.enabled,
    required this.onTap,
  });

  final GarmentItem garment;
  final String? subtitle;
  final DockDragPayload payload;
  final bool enabled;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;

    final tile = Semantics(
      button: true,
      enabled: enabled,
      label: 'Thêm ${garment.name}',
      child: Material(
        color: colors.softStone,
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ExcludeSemantics(
            child: SizedBox(
              width: 90,
              child: Padding(
                padding: const EdgeInsets.all(6),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: Container(
                        decoration: BoxDecoration(
                          color: colors.canvas,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        padding: const EdgeInsets.all(4),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: GarmentImage(item: garment, fit: BoxFit.contain),
                        ),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      garment.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: textTheme.bodySmall?.copyWith(
                        color: colors.charcoalInk,
                        fontWeight: FontWeight.w600,
                        fontSize: 11,
                      ),
                    ),
                    if (subtitle != null)
                      Text(
                        subtitle!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: textTheme.bodySmall?.copyWith(
                          color: colors.warmUmber,
                          fontSize: 10,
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

    if (!enabled) return tile;

    return LongPressDraggable<DockDragPayload>(
      data: payload,
      feedback: Material(
        color: Colors.transparent,
        child: Container(
          width: 96,
          height: 96,
          decoration: BoxDecoration(
            color: colors.canvas.withValues(alpha: 0.92),
            borderRadius: BorderRadius.circular(16),
            boxShadow: [
              BoxShadow(
                color: colors.charcoalInk.withValues(alpha: 0.18),
                blurRadius: 16,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          padding: const EdgeInsets.all(6),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: GarmentImage(item: garment, fit: BoxFit.contain),
          ),
        ),
      ),
      childWhenDragging: Opacity(opacity: 0.35, child: tile),
      child: tile,
    );
  }
}
