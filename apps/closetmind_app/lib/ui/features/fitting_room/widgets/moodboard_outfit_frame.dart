part of 'moodboard_canvas.dart';

class _OutfitFrameNode extends StatefulWidget {
  const _OutfitFrameNode({
    required this.look,
    required this.isActive,
    required this.isLeading,
    required this.isDropHovered,
    required this.isHost,
    required this.isRoomOpen,
    required this.canDelete,
    required this.heartCount,
    required this.fireCount,
    required this.myReaction,
    required this.commentCount,
    required this.mode,
    required this.fromCache,
    this.localBeforeBytes,
    this.localResultBytes,
    this.selectedEntryId,
    this.draggingEntryId,
    this.resizingStickerKey,
    this.resizingScale,
    required this.onSelectFrame,
    required this.onModeChanged,
    this.onHeaderDragStart,
    this.onHeaderDragUpdate,
    this.onHeaderDragEnd,
    required this.onSelectSticker,
    required this.onStickerDragStart,
    required this.onStickerDragUpdate,
    required this.onStickerDragEnd,
    required this.onResizeStart,
    required this.onResizeUpdate,
    required this.onResizeEnd,
    required this.onBringToFront,
    required this.onMoveToScratchpad,
    required this.onRemoveItem,
    required this.onVote,
    required this.onOpenComments,
    required this.onOpenTryOn,
    this.onClearTryOn,
    this.onDeleteLook,
  });

  final RoomOutfitLook look;
  final bool isActive;
  final bool isLeading;
  final bool isDropHovered;
  final bool isHost;
  final bool isRoomOpen;
  final bool canDelete;
  final int heartCount;
  final int fireCount;
  final String? myReaction;
  final int commentCount;
  final _FrameViewMode mode;
  final bool fromCache;
  final Uint8List? localBeforeBytes;
  final Uint8List? localResultBytes;
  final String? selectedEntryId;
  final String? draggingEntryId;
  final String? resizingStickerKey;
  final double? resizingScale;
  final VoidCallback onSelectFrame;
  final ValueChanged<_FrameViewMode> onModeChanged;
  final VoidCallback? onHeaderDragStart;
  final ValueChanged<Offset>? onHeaderDragUpdate;
  final VoidCallback? onHeaderDragEnd;
  final ValueChanged<String> onSelectSticker;
  final ValueChanged<RoomGarmentSnapshot> onStickerDragStart;
  final ValueChanged<Offset> onStickerDragUpdate;
  final ValueChanged<RoomGarmentSnapshot> onStickerDragEnd;
  final ValueChanged<RoomGarmentSnapshot> onResizeStart;
  final ValueChanged<Offset> onResizeUpdate;
  final ValueChanged<RoomGarmentSnapshot> onResizeEnd;
  final ValueChanged<String> onBringToFront;
  final ValueChanged<RoomGarmentSnapshot> onMoveToScratchpad;
  final ValueChanged<String> onRemoveItem;
  final ValueChanged<String> onVote;
  final VoidCallback onOpenComments;
  final VoidCallback onOpenTryOn;
  final VoidCallback? onClearTryOn;
  final VoidCallback? onDeleteLook;

  @override
  State<_OutfitFrameNode> createState() => _OutfitFrameNodeState();
}

class _OutfitFrameNodeState extends State<_OutfitFrameNode> {
  String? _burstEmoji;
  int _burstSeq = 0;

  void _handleVoteTap(String reaction) {
    if (widget.myReaction != reaction) {
      AtelierHaptics.light();
      setState(() {
        _burstEmoji = reaction == 'heart' ? '❤️' : '🔥';
        _burstSeq++;
      });
    } else {
      AtelierHaptics.selection();
    }
    widget.onVote(reaction);
  }

  @override
  Widget build(BuildContext context) {
    final look = widget.look;
    final isActive = widget.isActive;
    final isLeading = widget.isLeading;
    final isDropHovered = widget.isDropHovered;
    final isHost = widget.isHost;
    final isRoomOpen = widget.isRoomOpen;
    final canDelete = widget.canDelete;
    final heartCount = widget.heartCount;
    final fireCount = widget.fireCount;
    final myReaction = widget.myReaction;
    final commentCount = widget.commentCount;
    final mode = widget.mode;
    final onSelectFrame = widget.onSelectFrame;
    final onModeChanged = widget.onModeChanged;
    final onHeaderDragStart = widget.onHeaderDragStart;
    final onHeaderDragUpdate = widget.onHeaderDragUpdate;
    final onHeaderDragEnd = widget.onHeaderDragEnd;
    final onOpenComments = widget.onOpenComments;
    final onOpenTryOn = widget.onOpenTryOn;
    final onDeleteLook = widget.onDeleteLook;

    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);

    final sortedItems = [...look.items]
      ..sort((a, b) => (a.zIndex ?? 0).compareTo(b.zIndex ?? 0));

    final borderColor = isDropHovered
        ? colors.terracotta
        : (isLeading || isActive ? colors.terracotta : colors.hairlineSand);

    return Stack(
      clipBehavior: Clip.none,
      children: [
        Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // 1. Figma Frame Top Header (draggable)
            GestureDetector(
              excludeFromSemantics: true,
              behavior: HitTestBehavior.opaque,
              onTap: onSelectFrame,
              onPanStart:
                  onHeaderDragStart != null ? (_) => onHeaderDragStart() : null,
              onPanUpdate: onHeaderDragUpdate != null
                  ? (d) => onHeaderDragUpdate(d.delta)
                  : null,
              onPanEnd:
                  onHeaderDragEnd != null ? (_) => onHeaderDragEnd() : null,
              child: SizedBox(
                height: kOutfitFrameHeaderHeight,
                child: Row(
                  children: [
                    ExcludeSemantics(
                      child: Icon(
                        Icons.drag_indicator_rounded,
                        size: 16,
                        color: isActive
                            ? colors.deepTerracottaInk
                            : colors.warmUmber,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        look.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.labelLarge?.copyWith(
                          color: isActive
                              ? colors.charcoalInk
                              : colors.warmUmber,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    if (isLeading) ...[
                      const SizedBox(width: 6),
                      Container(
                        key: Key('leading_badge_${look.id}'),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: colors.terracottaWash,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          'Dẫn đầu',
                          style: textTheme.labelSmall?.copyWith(
                            color: colors.deepTerracottaInk,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                    const Spacer(),
                    _FrameModeToggle(
                      lookId: look.id,
                      isActive: isActive,
                      mode: mode,
                      hasAiPreview: look.tryOnPreview != null,
                      onChanged: onModeChanged,
                    ),
                    if (canDelete && onDeleteLook != null)
                      IconButton(
                        key: Key('delete_look_${look.id}'),
                        tooltip: 'Xóa ${look.title}',
                        constraints: const BoxConstraints(
                          minWidth: 48,
                          minHeight: 48,
                        ),
                        padding: EdgeInsets.zero,
                        onPressed: onDeleteLook,
                        icon: Icon(
                          Icons.close_rounded,
                          size: 18,
                          color: colors.warmUmber,
                        ),
                      ),
                  ],
                ),
              ),
            ),

            // 2. Artboard Body (Flat-lay Stickers OR AI Preview)
            GestureDetector(
              excludeFromSemantics: true,
              onTap: onSelectFrame,
              child: Container(
                height: kOutfitFrameBodyHeight,
                decoration: BoxDecoration(
                  color: colors.canvas,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(
                    color: borderColor,
                    width: isDropHovered || isActive ? 2 : 1,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: colors.charcoalInk.withValues(alpha: 0.06),
                      blurRadius: 14,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                clipBehavior: Clip.none,
                child: mode == _FrameViewMode.canvas
                    ? _buildCanvasBody(context, sortedItems)
                    : _buildAiBody(context),
              ),
            ),

            // 3. Bottom Action Pill Bar
            const SizedBox(height: 6),
            SizedBox(
              height: kOutfitFrameFooterHeight - 6,
              child: Row(
                children: [
                  _FramePillButton(
                    key: Key('vote_heart_${look.id}'),
                    label: '❤️ $heartCount',
                    semanticLabel: 'Thích ${look.title} ($heartCount)',
                    selected: myReaction == 'heart',
                    onTap: isRoomOpen ? () => _handleVoteTap('heart') : null,
                  ),
                  const SizedBox(width: 4),
                  _FramePillButton(
                    key: Key('vote_fire_${look.id}'),
                    label: '🔥 $fireCount',
                    semanticLabel: 'Chất ${look.title} ($fireCount)',
                    selected: myReaction == 'fire',
                    onTap: isRoomOpen ? () => _handleVoteTap('fire') : null,
                  ),
                  const SizedBox(width: 4),
                  _FramePillButton(
                    key: Key('open_comments_${look.id}'),
                    icon: Icons.chat_bubble_outline_rounded,
                    label: '$commentCount',
                    semanticLabel: 'Góp ý ${look.title} ($commentCount)',
                    selected: false,
                    onTap: onOpenComments,
                  ),
                  const SizedBox(width: 4),
                  Flexible(
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: _FrameTryOnPill(
                        key: Key('open_tryon_${look.id}'),
                        isHost: isHost,
                        lookTitle: look.title,
                        onTap: isRoomOpen ? onOpenTryOn : null,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        if (!disableAnimations && _burstEmoji != null)
          Positioned.fill(
            child: IgnorePointer(
              child: ExcludeSemantics(
                child: _ReactionBurstLayer(
                  emoji: _burstEmoji!,
                  burstSeq: _burstSeq,
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildCanvasBody(
    BuildContext context,
    List<RoomGarmentSnapshot> sortedItems,
  ) {
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;

    if (sortedItems.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.checkroom_outlined,
                size: 32,
                color: colors.warmUmber.withValues(alpha: 0.65),
              ),
              const SizedBox(height: 8),
              Text(
                'Kéo thả hoặc chạm đồ\nđể phối vào ${widget.look.title}',
                textAlign: TextAlign.center,
                style: textTheme.bodySmall?.copyWith(color: colors.warmUmber),
              ),
              const SizedBox(height: 4),
              Text(
                'Phối bởi ${widget.look.authorName} · 0/${FittingRoom.maxBoardItems} món',
                style: ClosetTypography.tabular(
                  textTheme.labelSmall?.copyWith(color: colors.warmUmber),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned(
          left: 12,
          bottom: 8,
          child: IgnorePointer(
            child: Text(
              '${sortedItems.length}/${FittingRoom.maxBoardItems} món',
              style: ClosetTypography.tabular(
                textTheme.labelSmall?.copyWith(color: colors.warmUmber),
              ),
            ),
          ),
        ),
        for (final item in sortedItems)
          if (widget.draggingEntryId != item.entryId)
            _buildStickerInsideFrame(context, item),
      ],
    );
  }

  Widget _buildStickerInsideFrame(
    BuildContext context,
    RoomGarmentSnapshot item,
  ) {
    final slot = RoomGarmentSnapshot.defaultFrameSlotFor(
      item.category,
      existing: widget.look.items,
    );
    final normX = (item.posX ?? slot.posX).clamp(0.08, 0.92);
    final normY = (item.posY ?? slot.posY).clamp(0.08, 0.92);
    final keyId = '${widget.look.id}_${item.entryId}';
    final scale =
        widget.resizingStickerKey == keyId && widget.resizingScale != null
        ? widget.resizingScale!
        : (item.scale ?? slot.scale);
    final size = 108.0 * scale;
    final isSelected = widget.selectedEntryId == item.entryId;

    return Positioned(
      left: normX * kOutfitFrameWidth - size / 2,
      top: normY * kOutfitFrameBodyHeight - size / 2 - (isSelected ? 52 : 0),
      child: _StickerNode(
        garment: item,
        size: size,
        selected: isSelected,
        canEdit: widget.isRoomOpen,
        onTap: () => widget.onSelectSticker(item.entryId),
        onDragStart: () => widget.onStickerDragStart(item),
        onDragUpdate: widget.onStickerDragUpdate,
        onDragEnd: () => widget.onStickerDragEnd(item),
        onResizeStart: () => widget.onResizeStart(item),
        onResizeUpdate: widget.onResizeUpdate,
        onResizeEnd: () => widget.onResizeEnd(item),
        onBringToFront: () => widget.onBringToFront(item.entryId),
        onSecondaryMove: () => widget.onMoveToScratchpad(item),
        secondaryMoveLabel: 'Ra nháp',
        onRemove: () => widget.onRemoveItem(item.entryId),
      ),
    );
  }

  Widget _buildAiBody(BuildContext context) {
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;
    final preview = widget.look.tryOnPreview;

    if (preview == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.auto_awesome_outlined,
                size: 32,
                color: colors.warmUmber,
              ),
              const SizedBox(height: 8),
              Text(
                widget.isHost
                    ? 'Chưa có ảnh mặc thử AI cho ${widget.look.title}'
                    : 'Chưa có ảnh mặc thử AI cho ${widget.look.title}.\nChỉ chủ phòng mới chiếu ảnh AI lên khung này — bạn vẫn có thể bấm "Thử riêng" bên dưới.',
                textAlign: TextAlign.center,
                style: textTheme.bodySmall?.copyWith(color: colors.warmUmber),
              ),
              if (widget.isHost && widget.isRoomOpen) ...[
                const SizedBox(height: 12),
                TactileButton(
                  label: 'Mặc thử ngay',
                  icon: const Icon(Icons.auto_awesome_rounded, size: 16),
                  variant: ClosetButtonVariant.aiAccent,
                  onPressed: widget.onOpenTryOn,
                ),
              ],
            ],
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.all(10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Đang mặc thử: ${preview.garmentName}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.labelMedium?.copyWith(
                    color: colors.charcoalInk,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (widget.fromCache)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: colors.softStone,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text('Cache', style: textTheme.labelSmall),
                ),
              if (widget.isHost && widget.onClearTryOn != null)
                IconButton(
                  tooltip: 'Gỡ ảnh thử đồ',
                  constraints: const BoxConstraints(
                    minWidth: 48,
                    minHeight: 48,
                  ),
                  onPressed: widget.onClearTryOn,
                  icon: Icon(
                    Icons.delete_outline_rounded,
                    size: 18,
                    color: colors.warmUmber,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: widget.localBeforeBytes != null &&
                      widget.localResultBytes != null
                  ? BeforeAfterSlider(
                      beforeBytes: widget.localBeforeBytes!,
                      afterBytes: widget.localResultBytes!,
                    )
                  : Image.network(
                      preview.resultImageUrl,
                      semanticLabel: 'Ảnh mặc thử AI ${widget.look.title}',
                      fit: BoxFit.contain,
                      errorBuilder: (_, _, _) => Center(
                        child: Text(
                          'Không tải được ảnh mặc thử.',
                          style: textTheme.bodySmall,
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
