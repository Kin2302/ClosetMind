import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../../domain/models/wardrobe_insights.dart';
import '../../../core/theme/closet_colors.dart';
import '../../../core/theme/closet_typography.dart';

class UtilizationRingCard extends StatelessWidget {
  const UtilizationRingCard({super.key, required this.insights});

  final WardrobeInsights insights;

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final textScale = MediaQuery.textScalerOf(context).scale(1);
    final isLargeText = textScale >= 1.4;
    final ringSize = 112 * textScale.clamp(1.0, 1.5);
    final percent = (insights.utilizationRate * 100).round();

    final ring = Semantics(
      label: 'Tỷ lệ khai thác 30 ngày: $percent%',
      excludeSemantics: true,
      child: SizedBox(
        width: ringSize,
        height: ringSize,
        child: TweenAnimationBuilder<double>(
        tween: Tween<double>(begin: 0, end: insights.utilizationRate.clamp(0.0, 1.0)),
        duration: disableAnimations
            ? Duration.zero
            : const Duration(milliseconds: 550),
        curve: Curves.easeOutCubic,
        builder: (context, value, _) {
          return CustomPaint(
            painter: _RingPainter(
              progress: value,
              trackColor: colors.sageMist,
              progressColor: colors.deepSage,
            ),
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '${(value * 100).round()}%',
                    style: ClosetTypography.tabular(
                      textTheme.headlineMedium?.copyWith(
                        color: colors.deepSage,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Text(
                    '30 ngày',
                    style: textTheme.labelSmall?.copyWith(
                      color: colors.warmUmber,
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
      ),
    );

    final metrics = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text('Điểm khai thác tủ đồ', style: textTheme.headlineMedium),
        ),
        const SizedBox(height: 6),
        Text(
          '${insights.wornLast30DaysCount}/${insights.totalItems} món đã mặc trong 30 ngày qua.',
          style: ClosetTypography.tabular(textTheme.bodyMedium),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 12,
          runSpacing: 6,
          children: [
            _MetricPill(
              label: 'Tổng lượt mặc',
              value: '${insights.totalWears}',
            ),
            _MetricPill(
              label: 'Trung bình',
              value: '${insights.averageWears.toStringAsFixed(1)} lần/món',
            ),
          ],
        ),
      ],
    );

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.canvas,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: colors.hairlineSand),
      ),
      child: isLargeText
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(child: ring),
                const SizedBox(height: 16),
                metrics,
              ],
            )
          : Row(
              children: [
                ring,
                const SizedBox(width: 16),
                Expanded(child: metrics),
              ],
            ),
    );
  }
}

class _MetricPill extends StatelessWidget {
  const _MetricPill({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: colors.sageMist,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        '$label: $value',
        style: ClosetTypography.tabular(
          textTheme.labelMedium?.copyWith(color: colors.deepSage),
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  const _RingPainter({
    required this.progress,
    required this.trackColor,
    required this.progressColor,
  });

  final double progress;
  final Color trackColor;
  final Color progressColor;

  @override
  void paint(Canvas canvas, Size size) {
    const strokeWidth = 10.0;
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (math.min(size.width, size.height) - strokeWidth) / 2;

    final trackPaint = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth;

    final progressPaint = Paint()
      ..color = progressColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;

    canvas.drawCircle(center, radius, trackPaint);
    if (progress > 0) {
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        -math.pi / 2,
        2 * math.pi * progress,
        false,
        progressPaint,
      );
    }
  }

  @override
  bool shouldRepaint(_RingPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.trackColor != trackColor ||
      oldDelegate.progressColor != progressColor;
}
