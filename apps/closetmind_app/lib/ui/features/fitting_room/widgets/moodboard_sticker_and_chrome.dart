part of 'moodboard_canvas.dart';

class _StickerNode extends StatelessWidget {
  const _StickerNode({
    required this.garment,
    required this.size,
    required this.selected,
    this.badgeLabel,
    required this.canEdit,
    required this.onTap,
    required this.onDragStart,
    required this.onDragUpdate,
    required this.onDragEnd,
    required this.onResizeStart,
    required this.onResizeUpdate,
    required this.onResizeEnd,
    required this.onBringToFront,
    this.onSecondaryMove,
    required this.secondaryMoveLabel,
    required this.onRemove,
  });

  final RoomGarmentSnapshot garment;
  final double size;
  final bool selected;
  final String? badgeLabel;
  final bool canEdit;
  final VoidCallback onTap;
  final VoidCallback onDragStart;
  final ValueChanged<Offset> onDragUpdate;
  final VoidCallback onDragEnd;
  final VoidCallback onResizeStart;
  final ValueChanged<Offset> onResizeUpdate;
  final VoidCallback onResizeEnd;
  final VoidCallback onBringToFront;
  final VoidCallback? onSecondaryMove;
  final String secondaryMoveLabel;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (selected && canEdit) ...[
          Container(
            decoration: BoxDecoration(
              color: colors.espressoBlack,
              borderRadius: BorderRadius.circular(999),
              boxShadow: [
                BoxShadow(
                  color: colors.charcoalInk.withValues(alpha: 0.2),
                  blurRadius: 8,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _MicroBarAction(
                  label: 'Lên',
                  semanticLabel: 'Đưa món đồ lên lớp trên',
                  icon: Icons.flip_to_front_rounded,
                  onTap: onBringToFront,
                ),
                if (onSecondaryMove != null)
                  _MicroBarAction(
                    label: secondaryMoveLabel,
                    semanticLabel: secondaryMoveLabel == 'Ra nháp'
                        ? 'Chuyển món đồ ra vùng nháp'
                        : 'Đưa món đồ vào khung',
                    icon: Icons.drive_file_move_outline,
                    onTap: onSecondaryMove!,
                  ),
                _MicroBarAction(
                  label: 'Gỡ',
                  semanticLabel: 'Gỡ món đồ khỏi bảng',
                  icon: Icons.close_rounded,
                  onTap: onRemove,
                ),
              ],
            ),
          ),
          const SizedBox(height: 4),
        ],
        Stack(
          clipBehavior: Clip.none,
          children: [
            Semantics(
              button: true,
              selected: selected,
              label: garment.name,
              onTap: onTap,
              excludeSemantics: true,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onTap,
                onPanStart: canEdit ? (_) => onDragStart() : null,
                onPanUpdate: canEdit ? (d) => onDragUpdate(d.delta) : null,
                onPanEnd: canEdit ? (_) => onDragEnd() : null,
                child: Container(
                  width: size,
                  height: size,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    border: selected
                        ? Border.all(color: colors.terracotta, width: 1.75)
                        : null,
                    boxShadow: [
                      BoxShadow(
                        color: colors.charcoalInk.withValues(alpha: 0.08),
                        blurRadius: 10,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: GarmentImage(
                      item: garment.toTempGarmentItem(),
                      fit: BoxFit.contain,
                    ),
                  ),
                ),
              ),
            ),
            if (badgeLabel != null)
              Positioned(
                left: 4,
                top: 4,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: colors.espressoBlack.withValues(alpha: 0.8),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    badgeLabel!,
                    style: textTheme.labelSmall?.copyWith(
                      color: colors.canvas,
                      fontSize: 10,
                    ),
                  ),
                ),
              ),
            if (selected && canEdit)
              Positioned(
                right: -14,
                bottom: -14,
                child: Semantics(
                  label: 'Thay đổi kích thước ${garment.name}',
                  hint: 'Kéo để phóng to hoặc thu nhỏ',
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onPanStart: (_) => onResizeStart(),
                    onPanUpdate: (d) => onResizeUpdate(d.delta),
                    onPanEnd: (_) => onResizeEnd(),
                    child: SizedBox(
                      width: 48,
                      height: 48,
                      child: Center(
                        child: Container(
                          width: 16,
                          height: 16,
                          decoration: BoxDecoration(
                            color: colors.canvas,
                            borderRadius: BorderRadius.circular(4),
                            border: Border.all(
                              color: colors.terracotta,
                              width: 2,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _MicroBarAction extends StatelessWidget {
  const _MicroBarAction({
    required this.label,
    this.semanticLabel,
    required this.icon,
    required this.onTap,
  });

  final String label;
  final String? semanticLabel;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    final effectiveLabel = semanticLabel ?? label;
    return Semantics(
      button: true,
      label: effectiveLabel,
      child: Tooltip(
        message: effectiveLabel,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(999),
          child: ExcludeSemantics(
            child: ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(icon, size: 14, color: colors.canvas),
                    const SizedBox(width: 3),
                    Text(
                      label,
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: colors.canvas,
                        fontWeight: FontWeight.w600,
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
}

class _FigmaFloatingToolbar extends StatelessWidget {
  const _FigmaFloatingToolbar({
    required this.canCreateLook,
    required this.isRoomOpen,
    required this.onCreateLook,
    required this.onToggleDock,
    required this.onFitCanvas,
    required this.onOpenInvite,
  });

  final bool canCreateLook;
  final bool isRoomOpen;
  final VoidCallback onCreateLook;
  final VoidCallback onToggleDock;
  final VoidCallback onFitCanvas;
  final VoidCallback onOpenInvite;

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    return Material(
      color: colors.espressoBlack,
      elevation: 10,
      borderRadius: BorderRadius.circular(999),
      clipBehavior: Clip.antiAlias,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _ToolbarItem(
                key: const Key('create_look_button'),
                icon: Icons.add_box_outlined,
                label: 'Khung',
                semanticLabel: 'Tạo khung bộ đồ mới',
                onTap: canCreateLook ? onCreateLook : null,
              ),
              _ToolbarItem(
                key: const Key('toggle_garment_dock_button'),
                icon: Icons.checkroom_rounded,
                label: 'Đồ',
                semanticLabel: 'Mở khay đồ',
                highlighted: true,
                onTap: isRoomOpen ? onToggleDock : null,
              ),
              _ToolbarItem(
                key: const Key('canvas_fit_button'),
                icon: Icons.fit_screen_outlined,
                label: 'Căn vừa',
                semanticLabel: 'Căn vừa toàn bộ khung trên bảng',
                onTap: onFitCanvas,
              ),
              _ToolbarItem(
                key: const Key('open_invite_sheet_button'),
                icon: Icons.qr_code_2_rounded,
                label: 'Mời',
                semanticLabel: 'Mời bạn vào phòng bằng mã hoặc QR',
                onTap: onOpenInvite,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ToolbarItem extends StatelessWidget {
  const _ToolbarItem({
    super.key,
    required this.icon,
    required this.label,
    required this.semanticLabel,
    this.highlighted = false,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final String semanticLabel;
  final bool highlighted;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    final fg = onTap == null
        ? colors.warmUmber
        : (highlighted ? colors.terracottaWash : colors.canvas);
    return Semantics(
      button: true,
      enabled: onTap != null,
      label: semanticLabel,
      child: Tooltip(
        message: semanticLabel,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(999),
          child: ExcludeSemantics(
            child: ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(icon, size: 18, color: fg),
                    const SizedBox(width: 5),
                    Text(
                      label,
                      style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        color: fg,
                        fontWeight: FontWeight.w600,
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
}

class _DotGridPainter extends CustomPainter {
  const _DotGridPainter({required this.dotColor});

  final Color dotColor;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = dotColor.withValues(alpha: 0.7)
      ..strokeCap = StrokeCap.round;
    const spacing = 24.0;
    for (double x = spacing; x < size.width; x += spacing) {
      for (double y = spacing; y < size.height; y += spacing) {
        canvas.drawCircle(Offset(x, y), 1.2, paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DotGridPainter oldDelegate) =>
      oldDelegate.dotColor != dotColor;
}
