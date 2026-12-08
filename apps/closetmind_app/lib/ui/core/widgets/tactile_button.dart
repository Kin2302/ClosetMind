import 'package:flutter/material.dart';

import '../theme/atelier_motion.dart';
import '../theme/closet_colors.dart';

enum ClosetButtonVariant { primary, secondary, ghost, aiAccent, destructive }

/// Pill button with 48dp minimum touch target, tactile 0.97 press feedback,
/// and automatic Reduce Motion compliance.
class TactileButton extends StatefulWidget {
  const TactileButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.variant = ClosetButtonVariant.primary,
    this.isLoading = false,
    this.expanded = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final Widget? icon;
  final ClosetButtonVariant variant;
  final bool isLoading;
  final bool expanded;

  @override
  State<TactileButton> createState() => _TactileButtonState();
}

class _TactileButtonState extends State<TactileButton> {
  bool _pressed = false;

  bool get _enabled => widget.onPressed != null && !widget.isLoading;

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);

    final (Color bg, Color fg, Color? border) = switch (widget.variant) {
      ClosetButtonVariant.primary => (
        colors.espressoBlack,
        colors.canvas,
        null,
      ),
      ClosetButtonVariant.secondary => (
        colors.softStone,
        colors.charcoalInk,
        colors.hairlineSand,
      ),
      ClosetButtonVariant.ghost => (
        Colors.transparent,
        colors.charcoalInk,
        colors.hairlineSand,
      ),
      ClosetButtonVariant.aiAccent => (
        colors.terracottaWash,
        colors.deepTerracottaInk,
        colors.terracotta,
      ),
      ClosetButtonVariant.destructive => (
        colors.crimsonContainer,
        colors.crimson,
        null,
      ),
    };

    final effectiveBg = (_enabled || widget.isLoading)
        ? bg
        : bg.withValues(alpha: 0.55);

    final child = Material(
      color: effectiveBg,
      shape: StadiumBorder(
        side: border != null ? BorderSide(color: border) : BorderSide.none,
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: _enabled
            ? () {
                AtelierHaptics.light();
                widget.onPressed!();
              }
            : null,
        onHighlightChanged: (active) {
          if (_enabled && mounted) {
            setState(() => _pressed = active);
          }
        },
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minHeight: 48,
            minWidth: widget.expanded ? double.infinity : 48,
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            child: Row(
              mainAxisSize: widget.expanded
                  ? MainAxisSize.max
                  : MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (widget.isLoading) ...[
                  SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: fg,
                      semanticsLabel: 'Đang xử lý',
                    ),
                  ),
                  const SizedBox(width: 10),
                ] else if (widget.icon != null) ...[
                  IconTheme(
                    data: IconThemeData(color: fg, size: 18),
                    child: widget.icon!,
                  ),
                  const SizedBox(width: 8),
                ],
                Flexible(
                  child: Text(
                    widget.label,
                    maxLines: 2,
                    textAlign: TextAlign.center,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.labelLarge?.copyWith(color: fg),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    if (disableAnimations) {
      return Semantics(button: true, enabled: _enabled, child: child);
    }

    return Semantics(
      button: true,
      enabled: _enabled,
      child: AnimatedScale(
        scale: _pressed ? 0.97 : 1.0,
        duration: AtelierMotion.tap,
        curve: AtelierMotion.easeOut,
        child: child,
      ),
    );
  }
}
