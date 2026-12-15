import 'package:flutter/material.dart';

import '../../../../domain/models/fashion_ai_models.dart';
import '../../../../domain/models/wardrobe_catalog.dart';
import '../../../core/theme/atelier_motion.dart';
import '../../../core/theme/closet_colors.dart';
import '../../../core/widgets/tactile_button.dart';

class AiUnderstoodBar extends StatelessWidget {
  const AiUnderstoodBar({super.key, required this.items});

  final List<String> items;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);

    return Semantics(
      container: true,
      liveRegion: true,
      child: AnimatedSize(
        duration: disableAnimations ? Duration.zero : AtelierMotion.fast,
        curve: AtelierMotion.easeOut,
        child: Container(
          key: const Key('ai_understood_bar'),
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: colors.sageMist,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: colors.deepSage.withValues(alpha: 0.25)),
          ),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ExcludeSemantics(
                    child: Icon(
                      Icons.auto_awesome_outlined,
                      size: 16,
                      color: colors.deepSage,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    'AI đã hiểu:',
                    style: textTheme.labelMedium?.copyWith(
                      color: colors.deepSage,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
              for (final chip in items)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: colors.canvas,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: colors.deepSage.withValues(alpha: 0.25),
                    ),
                  ),
                  child: Text(
                    chip,
                    style: textTheme.labelMedium?.copyWith(
                      color: colors.charcoalInk,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class MissingItemsCard extends StatelessWidget {
  const MissingItemsCard({
    super.key,
    required this.items,
    this.onAddMissingItem,
  });

  final List<MissingItemAlert> items;
  final ValueChanged<String>? onAddMissingItem;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;

    return Semantics(
      container: true,
      liveRegion: true,
      child: Container(
        key: const Key('missing_items_card'),
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: colors.terracottaWash,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: colors.terracotta.withValues(alpha: 0.35)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 12,
              runSpacing: 8,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Gợi ý món còn thiếu',
                      style: textTheme.labelLarge?.copyWith(
                        color: colors.deepTerracottaInk,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Bổ sung thêm các món dưới đây giúp bộ đồ hài hòa hơn.',
                      style: textTheme.bodySmall?.copyWith(
                        color: colors.warmUmber,
                      ),
                    ),
                  ],
                ),
                if (onAddMissingItem != null)
                  TactileButton(
                    key: const Key('add_missing_item_button'),
                    label: 'Thêm vào tủ',
                    icon: const Icon(Icons.add_rounded),
                    variant: ClosetButtonVariant.secondary,
                    onPressed: () =>
                        onAddMissingItem!(items.first.targetCategory),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            for (var i = 0; i < items.length; i++) ...[
              if (i > 0) const SizedBox(height: 8),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: colors.canvas,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: colors.terracotta.withValues(alpha: 0.2),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      WardrobeCatalog.categoryLabel(items[i].targetCategory),
                      style: textTheme.labelLarge?.copyWith(
                        color: colors.charcoalInk,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      items[i].reason,
                      style: textTheme.bodySmall?.copyWith(
                        color: colors.warmUmber,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class ExhaustedRotationBanner extends StatelessWidget {
  const ExhaustedRotationBanner({
    super.key,
    this.message,
    required this.onReset,
    this.busy = false,
  });

  final String? message;
  final VoidCallback onReset;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;
    final fallback =
        'Bạn đã lướt qua toàn bộ phương án đẹp nhất cho lựa chọn hiện tại.';
    final cleanMessage = (message ?? '').trim();

    return Semantics(
      container: true,
      liveRegion: true,
      child: Container(
        key: const Key('exhausted_rotation_banner'),
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: colors.canvas,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: colors.hairlineSand),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Đã xem hết các bộ phối phù hợp',
              style: textTheme.titleMedium?.copyWith(
                color: colors.charcoalInk,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              cleanMessage.isEmpty ? fallback : cleanMessage,
              style: textTheme.bodySmall?.copyWith(color: colors.warmUmber),
            ),
            const SizedBox(height: 12),
            TactileButton(
              key: const Key('exhausted_reset_button'),
              label: 'Xem lại từ đầu',
              icon: const Icon(Icons.refresh_rounded),
              variant: ClosetButtonVariant.secondary,
              isLoading: busy,
              onPressed: busy ? null : onReset,
            ),
          ],
        ),
      ),
    );
  }
}
