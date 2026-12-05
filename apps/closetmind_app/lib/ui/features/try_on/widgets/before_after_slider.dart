import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/closet_colors.dart';

/// Thanh kéo so sánh ảnh Trước / Sau bám ngón tay 1:1.
///
/// Dùng [ClipRect] trên lớp ảnh gốc đặt chồng chính xác lên ảnh kết quả để
/// giữ nguyên kích thước, không làm méo hay co giãn khi kéo.
class BeforeAfterSlider extends StatefulWidget {
  const BeforeAfterSlider({
    super.key,
    required this.beforeBytes,
    required this.afterBytes,
    this.initialPosition = 0.5,
    this.fillParent = false,
    this.borderRadius = const BorderRadius.all(Radius.circular(16)),
  });

  final Uint8List beforeBytes;
  final Uint8List afterBytes;
  final double initialPosition;
  final bool fillParent;
  final BorderRadius borderRadius;

  @override
  State<BeforeAfterSlider> createState() => _BeforeAfterSliderState();
}

class _BeforeAfterSliderState extends State<BeforeAfterSlider> {
  late double _position;
  bool _isFocused = false;

  @override
  void initState() {
    super.initState();
    _position = widget.initialPosition.clamp(0.05, 0.95);
  }

  void _updateFromLocalOffset(double dx, double width) {
    if (width <= 0) return;
    final next = (dx / width).clamp(0.05, 0.95);
    if (next == _position) return;
    setState(() => _position = next);
  }

  void _stepBy(double delta) {
    final next = (_position + delta).clamp(0.05, 0.95);
    if (next == _position) return;
    setState(() => _position = next);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;
    final percent = (_position * 100).round();

    return FocusableActionDetector(
      shortcuts: const <ShortcutActivator, Intent>{
        SingleActivator(LogicalKeyboardKey.arrowLeft): _StepSliderIntent(-0.1),
        SingleActivator(LogicalKeyboardKey.arrowRight): _StepSliderIntent(0.1),
      },
      actions: <Type, Action<Intent>>{
        _StepSliderIntent: CallbackAction<_StepSliderIntent>(
          onInvoke: (intent) {
            _stepBy(intent.delta);
            return null;
          },
        ),
      },
      onShowFocusHighlight: (focused) {
        if (_isFocused != focused) setState(() => _isFocused = focused);
      },
      child: Semantics(
        slider: true,
        label: 'So sánh ảnh trước và sau thử đồ',
        value: '$percent% ảnh gốc',
        increasedValue: '${((_position + 0.1).clamp(0.05, 0.95) * 100).round()}% ảnh gốc',
        decreasedValue: '${((_position - 0.1).clamp(0.05, 0.95) * 100).round()}% ảnh gốc',
        onIncrease: () => _stepBy(0.1),
        onDecrease: () => _stepBy(-0.1),
        child: DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            borderRadius: widget.borderRadius,
            border: _isFocused
                ? Border.all(color: colors.espressoBlack, width: 2)
                : null,
          ),
          child: widget.fillParent
              ? _buildInteractiveGlass(colors, textTheme)
              : AspectRatio(
                  aspectRatio: 3 / 4,
                  child: _buildInteractiveGlass(colors, textTheme),
                ),
        ),
      ),
    );
  }

  Widget _buildInteractiveGlass(ClosetColors colors, TextTheme textTheme) {
    return ClipRRect(
      borderRadius: widget.borderRadius,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          final dividerX = width * _position;

          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (details) =>
                _updateFromLocalOffset(details.localPosition.dx, width),
            onHorizontalDragStart: (details) =>
                _updateFromLocalOffset(details.localPosition.dx, width),
            onHorizontalDragUpdate: (details) =>
                _updateFromLocalOffset(details.localPosition.dx, width),
            child: Stack(
              fit: StackFit.expand,
              children: [
                Positioned.fill(
                  child: Image.memory(
                    widget.afterBytes,
                    fit: BoxFit.cover,
                    alignment: Alignment.topCenter,
                    gaplessPlayback: true,
                    excludeFromSemantics: true,
                  ),
                ),
                Positioned.fill(
                  child: ClipRect(
                    clipper: _LeftFractionClipper(_position),
                    child: Image.memory(
                      widget.beforeBytes,
                      fit: BoxFit.cover,
                      alignment: Alignment.topCenter,
                      gaplessPlayback: true,
                      excludeFromSemantics: true,
                    ),
                  ),
                ),
                Positioned(
                  top: widget.fillParent ? 18 : 12,
                  left: 16,
                  right: 16,
                  child: ExcludeSemantics(
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Flexible(
                          child: _CornerTag(
                            label: 'Ảnh gốc',
                            background: colors.espressoBlack.withValues(alpha: 0.82),
                            foreground: colors.canvas,
                            textTheme: textTheme,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: _CornerTag(
                            label: 'Sau thử đồ',
                            background: colors.deepTerracottaInk.withValues(alpha: 0.94),
                            foreground: colors.canvas,
                            textTheme: textTheme,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                Positioned(
                  top: 0,
                  bottom: 0,
                  left: (dividerX - 1).clamp(0.0, width - 2),
                  width: 2,
                  child: ColoredBox(color: colors.canvas),
                ),
                Positioned(
                  top: 0,
                  bottom: 0,
                  left: (dividerX - 24).clamp(0.0, width - 48),
                  width: 48,
                  child: Center(
                    child: Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: colors.canvas,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: colors.cabinetInk,
                          width: 1.6,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: colors.cabinetInk.withValues(alpha: 0.2),
                            blurRadius: 8,
                            offset: const Offset(0, 2),
                          ),
                        ],
                      ),
                      child: Icon(
                        Icons.compare_arrows_rounded,
                        size: 20,
                        color: colors.cabinetInk,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _StepSliderIntent extends Intent {
  const _StepSliderIntent(this.delta);

  final double delta;
}

class _CornerTag extends StatelessWidget {
  const _CornerTag({
    required this.label,
    required this.background,
    required this.foreground,
    required this.textTheme,
  });

  final String label;
  final Color background;
  final Color foreground;
  final TextTheme textTheme;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: textTheme.labelSmall?.copyWith(color: foreground),
      ),
    );
  }
}

class _LeftFractionClipper extends CustomClipper<Rect> {
  const _LeftFractionClipper(this.fraction);

  final double fraction;

  @override
  Rect getClip(Size size) =>
      Rect.fromLTWH(0, 0, size.width * fraction, size.height);

  @override
  bool shouldReclip(_LeftFractionClipper oldClipper) =>
      oldClipper.fraction != fraction;
}
