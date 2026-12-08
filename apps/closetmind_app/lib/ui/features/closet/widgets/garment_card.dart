import 'package:flutter/material.dart';

import '../../../../domain/models/garment_item.dart';
import '../../../../domain/models/wardrobe_catalog.dart';
import '../../../core/theme/closet_colors.dart';
import '../../../core/theme/closet_typography.dart';

/// Editorial Lookbook garment card: pure canvas frame, 3:4 Soft Stone sticker stage,
/// Hero image, wear badge, 48dp favorite hitbox (sibling semantics), real color swatches,
/// and optional VND price.
class GarmentCard extends StatelessWidget {
  const GarmentCard({
    super.key,
    required this.item,
    required this.onTap,
    required this.onToggleFavorite,
  });

  final GarmentItem item;
  final VoidCallback onTap;
  final VoidCallback onToggleFavorite;

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final colorNames = item.colors
        .take(3)
        .map(WardrobeCatalog.colorLabel)
        .join(', ');

    return Semantics(
      container: true,
      child: Stack(
        children: [
          Material(
            color: colors.canvas,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(color: colors.hairlineSand),
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AspectRatio(
                      aspectRatio: 3 / 4,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            ColoredBox(color: colors.softStone),
                            HeroMode(
                              enabled: !disableAnimations,
                              child: Hero(
                                tag: 'garment_${item.id}',
                                child: GarmentImage(item: item),
                              ),
                            ),
                            Positioned(
                              left: 8,
                              bottom: 8,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 9,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: colors.canvas.withValues(alpha: 0.92),
                                  borderRadius: BorderRadius.circular(999),
                                  border: Border.all(
                                    color: colors.hairlineSand,
                                  ),
                                ),
                                child: Text(
                                  item.wearCount > 0
                                      ? 'Mặc ${item.wearCount} lần'
                                      : 'Món mới',
                                  style: ClosetTypography.tabular(
                                    textTheme.labelSmall?.copyWith(
                                      letterSpacing: 0.2,
                                      color: colors.charcoalInk,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: textTheme.headlineSmall,
                          ),
                          const SizedBox(height: 6),
                          Semantics(
                            label: colorNames.isNotEmpty
                                ? 'Màu $colorNames, ${WardrobeCatalog.categoryLabel(item.category)}'
                                : WardrobeCatalog.categoryLabel(item.category),
                            excludeSemantics: true,
                            child: Row(
                              children: [
                                for (final colorCode in item.colors.take(3)) ...[
                                  Container(
                                    width: 11,
                                    height: 11,
                                    margin: const EdgeInsets.only(right: 4),
                                    decoration: BoxDecoration(
                                      color: WardrobeCatalog.colorSwatch(
                                        colorCode,
                                      ),
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: colors.hairlineSand,
                                        width: 1,
                                      ),
                                    ),
                                  ),
                                ],
                                const SizedBox(width: 2),
                                Expanded(
                                  child: Text(
                                    WardrobeCatalog.categoryLabel(item.category),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: textTheme.bodySmall,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (item.price != null) ...[
                            const SizedBox(height: 4),
                            Text(
                              WardrobeCatalog.formatVnd(item.price!),
                              style: ClosetTypography.tabular(
                                textTheme.labelMedium?.copyWith(
                                  color: colors.warmUmber,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 4),
                  ],
                ),
              ),
            ),
          ),
          Positioned(
            top: 10,
            right: 10,
            child: _FavoriteHitboxButton(
              isFavorite: item.isFavorite,
              garmentName: item.name,
              onTap: onToggleFavorite,
            ),
          ),
        ],
      ),
    );
  }
}

class _FavoriteHitboxButton extends StatelessWidget {
  const _FavoriteHitboxButton({
    required this.isFavorite,
    required this.garmentName,
    required this.onTap,
  });

  final bool isFavorite;
  final String garmentName;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    return Semantics(
      button: true,
      label: isFavorite
          ? 'Bỏ yêu thích $garmentName'
          : 'Yêu thích $garmentName',
      child: Material(
        type: MaterialType.transparency,
        child: InkResponse(
          onTap: onTap,
          radius: 24,
          child: SizedBox(
            width: 48,
            height: 48,
            child: Center(
              child: Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: colors.canvas.withValues(alpha: 0.94),
                  shape: BoxShape.circle,
                  border: Border.all(color: colors.hairlineSand),
                ),
                child: Icon(
                  isFavorite
                      ? Icons.favorite_rounded
                      : Icons.favorite_border_rounded,
                  size: 18,
                  color: isFavorite
                      ? colors.deepTerracottaInk
                      : colors.charcoalInk,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class GarmentImage extends StatelessWidget {
  const GarmentImage({
    super.key,
    required this.item,
    this.fit = BoxFit.cover,
    this.cacheWidth = 420,
  });

  final GarmentItem item;
  final BoxFit fit;
  final int? cacheWidth;

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;

    Widget fallback() => Center(
      child: Icon(
        Icons.checkroom_outlined,
        size: 36,
        color: colors.parchmentOutline,
      ),
    );

    if (item.imageUrl != null && item.imageUrl!.isNotEmpty) {
      return Image.network(
        item.imageUrl!,
        fit: fit,
        cacheWidth: cacheWidth,
        filterQuality: FilterQuality.medium,
        excludeFromSemantics: true,
        errorBuilder: (_, _, _) => fallback(),
      );
    }
    if (item.localAssetPath != null && item.localAssetPath!.isNotEmpty) {
      return Image.asset(
        item.localAssetPath!,
        fit: fit,
        cacheWidth: cacheWidth,
        filterQuality: FilterQuality.medium,
        excludeFromSemantics: true,
        errorBuilder: (_, _, _) => fallback(),
      );
    }
    return ExcludeSemantics(child: fallback());
  }
}
