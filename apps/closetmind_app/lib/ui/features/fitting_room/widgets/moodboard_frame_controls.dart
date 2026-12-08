part of 'moodboard_canvas.dart';

class _FrameModeToggle extends StatelessWidget {
  const _FrameModeToggle({
    required this.lookId,
    required this.isActive,
    required this.mode,
    required this.hasAiPreview,
    required this.onChanged,
  });

  final String lookId;
  final bool isActive;
  final _FrameViewMode mode;
  final bool hasAiPreview;
  final ValueChanged<_FrameViewMode> onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    final nextMode = mode == _FrameViewMode.canvas
        ? _FrameViewMode.aiPreview
        : _FrameViewMode.canvas;
    final label = mode == _FrameViewMode.canvas
        ? (hasAiPreview ? 'Ảnh AI' : 'AI')
        : 'Bảng vẽ';
    final tooltipMessage = mode == _FrameViewMode.canvas
        ? 'Xem ảnh AI của khung'
        : 'Quay lại bảng vẽ khung';

    return Semantics(
      button: true,
      label: tooltipMessage,
      child: Tooltip(
        message: tooltipMessage,
        child: Material(
          color: mode == _FrameViewMode.aiPreview
              ? colors.espressoBlack
              : colors.softStone,
          shape: StadiumBorder(side: BorderSide(color: colors.hairlineSand)),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            key: Key('stage_tab_ai_$lookId'),
            onTap: () => onChanged(nextMode),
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
                      Icon(
                        mode == _FrameViewMode.canvas
                            ? Icons.auto_awesome_outlined
                            : Icons.grid_view_rounded,
                        size: 13,
                        color: mode == _FrameViewMode.aiPreview
                            ? colors.canvas
                            : colors.charcoalInk,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        label,
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: mode == _FrameViewMode.aiPreview
                              ? colors.canvas
                              : colors.charcoalInk,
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
      ),
    );
  }
}

class _FramePillButton extends StatelessWidget {
  const _FramePillButton({
    super.key,
    this.icon,
    required this.label,
    required this.semanticLabel,
    required this.selected,
    required this.onTap,
  });

  final IconData? icon;
  final String label;
  final String semanticLabel;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    return Semantics(
      button: true,
      enabled: onTap != null,
      selected: selected,
      label: semanticLabel,
      child: AnimatedScale(
        scale: selected ? 1.04 : 1.0,
        duration: disableAnimations
            ? Duration.zero
            : const Duration(milliseconds: 160),
        curve: AtelierMotion.easeOut,
        child: Material(
          color: selected ? colors.terracottaWash : colors.canvas,
          shape: StadiumBorder(
            side: BorderSide(
              color: selected ? colors.terracotta : colors.hairlineSand,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: ExcludeSemantics(
              child: ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 7),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      if (icon != null) ...[
                        Icon(icon, size: 15, color: colors.charcoalInk),
                        const SizedBox(width: 4),
                      ],
                      Text(
                        label,
                        style: ClosetTypography.tabular(
                          textTheme.labelMedium?.copyWith(
                            color: selected
                                ? colors.deepTerracottaInk
                                : colors.charcoalInk,
                            fontWeight: FontWeight.w600,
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
    );
  }
}

class _ReactionBurstLayer extends StatefulWidget {
  const _ReactionBurstLayer({
    required this.emoji,
    required this.burstSeq,
  });

  final String emoji;
  final int burstSeq;

  @override
  State<_ReactionBurstLayer> createState() => _ReactionBurstLayerState();
}

class _ReactionBurstLayerState extends State<_ReactionBurstLayer>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 650),
    )..forward(from: 0.0);
  }

  @override
  void didUpdateWidget(covariant _ReactionBurstLayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.burstSeq != oldWidget.burstSeq) {
      _controller.forward(from: 0.0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        if (_controller.isDismissed || _controller.isCompleted) {
          return const SizedBox.shrink();
        }
        final t = _controller.value;
        return Stack(
          clipBehavior: Clip.none,
          children: [
            _particle(t, startX: 44, dx: -14, delay: 0.0, size: 22),
            _particle(t, startX: 74, dx: 12, delay: 0.10, size: 24),
            _particle(t, startX: 58, dx: 2, delay: 0.18, size: 18),
          ],
        );
      },
    );
  }

  Widget _particle(
    double t, {
    required double startX,
    required double dx,
    required double delay,
    required double size,
  }) {
    final local = ((t - delay) / (1.0 - delay)).clamp(0.0, 1.0);
    if (local <= 0.0 || local >= 1.0) return const SizedBox.shrink();
    final eased = AtelierMotion.easeOut.transform(local);
    final opacity =
        (local < 0.25 ? local / 0.25 : 1.0 - ((local - 0.25) / 0.75))
            .clamp(0.0, 1.0);
    final scale = 0.65 + 0.45 * math.sin(local * math.pi);
    return Positioned(
      left: startX + dx * eased,
      bottom: 48 + 92 * eased,
      child: Opacity(
        opacity: opacity,
        child: Transform.scale(
          scale: scale,
          child: Text(widget.emoji, style: TextStyle(fontSize: size)),
        ),
      ),
    );
  }
}

class _FrameTryOnPill extends StatelessWidget {
  const _FrameTryOnPill({
    super.key,
    required this.isHost,
    required this.lookTitle,
    required this.onTap,
  });

  final bool isHost;
  final String lookTitle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;
    final label = isHost ? 'Mặc thử' : 'Thử riêng';
    final semanticLabel = isHost
        ? 'Mặc thử $lookTitle'
        : 'Thử riêng $lookTitle (không chiếu lên phòng)';
    final tooltip = isHost
        ? 'Mặc thử $lookTitle và chiếu lên phòng'
        : 'Thử riêng $lookTitle (không chiếu lên phòng chung)';

    return Semantics(
      button: true,
      enabled: onTap != null,
      label: semanticLabel,
      child: Tooltip(
        message: tooltip,
        child: Material(
          color: onTap != null ? colors.terracottaWash : colors.softStone,
          shape: StadiumBorder(
            side: BorderSide(
              color: onTap != null ? colors.terracotta : colors.hairlineSand,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: ExcludeSemantics(
              child: ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 7),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.auto_awesome_rounded,
                        size: 14,
                        color: colors.deepTerracottaInk,
                      ),
                      const SizedBox(width: 3),
                      Flexible(
                        child: Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: textTheme.labelMedium?.copyWith(
                            color: colors.deepTerracottaInk,
                            fontWeight: FontWeight.w700,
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
    );
  }
}
