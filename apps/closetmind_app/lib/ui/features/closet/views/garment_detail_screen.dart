import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../../data/services/try_on_service.dart';
import '../../../../domain/models/garment_item.dart';
import '../../../../domain/models/wardrobe_catalog.dart';
import '../../../core/theme/closet_colors.dart';
import '../../../core/theme/closet_typography.dart';
import '../../../core/widgets/tactile_button.dart';
import '../../try_on/view_models/try_on_view_model.dart';
import '../view_models/closet_view_model.dart';

class GarmentDetailScreen extends StatelessWidget {
  const GarmentDetailScreen({super.key, required this.garmentId});

  final String garmentId;

  Future<void> _confirmDelete(
    BuildContext context,
    ClosetViewModel vm,
    GarmentItem item,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Xóa món đồ này?'),
        content: Text(
          'Món "${item.name}" sẽ bị xóa khỏi tủ đồ của bạn và không thể hoàn tác.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Hủy'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(
              'Xóa món',
              style: TextStyle(color: context.closetColors.crimson),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    final deleted = await vm.deleteGarment(item);
    if (deleted && context.mounted) {
      context.pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;
    final vm = context.watch<ClosetViewModel>();
    final item = vm.itemById(garmentId);

    if (item == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Chi tiết món đồ')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Semantics(
                  header: true,
                  child: Text('Không tìm thấy món đồ này', style: textTheme.headlineMedium),
                ),
                const SizedBox(height: 16),
                TactileButton(
                  label: 'Quay lại tủ đồ',
                  onPressed: () => context.pop(),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(WardrobeCatalog.categoryLabel(item.category)),
        actions: [
          if (!item.isSample)
            IconButton(
              key: const Key('edit_garment_button'),
              tooltip: 'Chỉnh sửa món đồ',
              onPressed: () => context.push('/closet/item/${item.id}/edit'),
              icon: Icon(
                Icons.edit_outlined,
                color: colors.charcoalInk,
                semanticLabel: 'Chỉnh sửa món đồ',
              ),
            ),
          IconButton(
            tooltip: item.isFavorite ? 'Bỏ yêu thích' : 'Yêu thích',
            onPressed: () => vm.toggleFavorite(item),
            icon: Icon(
              item.isFavorite
                  ? Icons.favorite_rounded
                  : Icons.favorite_border_rounded,
              color: item.isFavorite
                  ? colors.deepTerracottaInk
                  : colors.charcoalInk,
              semanticLabel: item.isFavorite ? 'Bỏ yêu thích' : 'Yêu thích',
            ),
          ),
          IconButton(
            tooltip: 'Xóa món đồ',
            onPressed: () => _confirmDelete(context, vm, item),
            icon: Icon(
              Icons.delete_outline_rounded,
              color: colors.crimson,
              semanticLabel: 'Xóa món đồ',
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: colors.canvas,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: colors.hairlineSand),
              ),
              child: AspectRatio(
                aspectRatio: 3 / 4,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: ColoredBox(
                    color: colors.softStone,
                    child: HeroMode(
                      enabled: !MediaQuery.disableAnimationsOf(context),
                      child: Hero(
                        tag: 'garment_${item.id}',
                        child: _DetailGarmentImage(item: item),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 20),
            Builder(
              builder: (context) {
                final isLargeHeader =
                    MediaQuery.textScalerOf(context).scale(1) >= 1.5;
                final titleBlock = Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (item.isSample)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: colors.terracottaWash,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            'MÓN ĐỒ MẪU',
                            style: textTheme.labelSmall?.copyWith(
                              color: colors.deepTerracottaInk,
                            ),
                          ),
                        ),
                      ),
                    Semantics(
                      header: true,
                      child: Text(item.name, style: textTheme.headlineLarge),
                    ),
                    if (item.subcategory != null &&
                        item.subcategory!.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        item.subcategory!,
                        style: textTheme.bodyMedium?.copyWith(
                          color: colors.warmUmber,
                        ),
                      ),
                    ],
                  ],
                );
                final priceWidget = item.price != null
                    ? Text(
                        WardrobeCatalog.formatVnd(item.price!),
                        style: ClosetTypography.tabular(
                          textTheme.titleMedium?.copyWith(
                            color: colors.charcoalInk,
                          ),
                        ),
                      )
                    : null;

                if (isLargeHeader) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      titleBlock,
                      if (priceWidget != null) ...[
                        const SizedBox(height: 6),
                        priceWidget,
                      ],
                    ],
                  );
                }
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: titleBlock),
                    if (priceWidget != null) ...[
                      const SizedBox(width: 12),
                      priceWidget,
                    ],
                  ],
                );
              },
            ),
            const SizedBox(height: 18),
            TactileButton(
              key: const Key('mark_worn_today_button'),
              label: 'Đã mặc hôm nay',
              icon: const Icon(Icons.check_circle_outline_rounded),
              expanded: true,
              isLoading: vm.isMutating,
              onPressed: vm.isMutating
                  ? null
                  : () async {
                      final ok = await vm.markWornToday(item);
                      if (ok && context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('Đã ghi nhận lượt mặc hôm nay.'),
                          ),
                        );
                      }
                    },
            ),
            if (TryOnService.isGarmentSupported(item)) ...[
              const SizedBox(height: 10),
              TactileButton(
                key: const Key('try_on_garment_button'),
                label: 'Thử đồ AI với món này',
                icon: const Icon(Icons.auto_awesome_outlined),
                variant: ClosetButtonVariant.aiAccent,
                expanded: true,
                onPressed: () {
                  context.read<TryOnViewModel>().selectOutfitByIds([item.id]);
                  context.go('/try-on');
                },
              ),
            ],
            const SizedBox(height: 20),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: colors.canvas,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: colors.hairlineSand),
              ),
              child: MediaQuery.textScalerOf(context).scale(1) >= 1.5
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _StatColumn(
                          label: 'Số lần mặc',
                          value: '${item.wearCount} lần',
                        ),
                        Divider(height: 20, color: colors.hairlineSand),
                        _StatColumn(
                          label: 'Lần mặc gần nhất',
                          value: WardrobeCatalog.formatLastWorn(
                            item.lastWornAt,
                          ),
                        ),
                      ],
                    )
                  : IntrinsicHeight(
                      child: Row(
                        children: [
                          Expanded(
                            child: _StatColumn(
                              label: 'Số lần mặc',
                              value: '${item.wearCount} lần',
                            ),
                          ),
                          VerticalDivider(
                            width: 1,
                            color: colors.hairlineSand,
                          ),
                          Expanded(
                            child: _StatColumn(
                              label: 'Lần mặc gần nhất',
                              value: WardrobeCatalog.formatLastWorn(
                                item.lastWornAt,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: colors.canvas,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: colors.hairlineSand),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Semantics(
                    header: true,
                    child: Text(
                      'Thông tin món đồ',
                      style: textTheme.headlineSmall,
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (item.colors.isNotEmpty)
                    _DetailRow(
                      label: 'Màu sắc',
                      value: item.colors
                          .map(WardrobeCatalog.colorLabel)
                          .join(', '),
                    ),
                  if (WardrobeCatalog.patternLabel(item.pattern) != null)
                    _DetailRow(
                      label: 'Họa tiết',
                      value: WardrobeCatalog.patternLabel(item.pattern)!,
                    ),
                  if (WardrobeCatalog.fitLabel(item.fit) != null)
                    _DetailRow(
                      label: 'Phom dáng',
                      value: WardrobeCatalog.fitLabel(item.fit)!,
                    ),
                  if (WardrobeCatalog.formalityLabel(item.formality) != null)
                    _DetailRow(
                      label: 'Độ trang trọng',
                      value: WardrobeCatalog.formalityLabel(item.formality)!,
                    ),
                  if (WardrobeCatalog.weatherWeightLabel(item.weatherWeight) !=
                      null)
                    _DetailRow(
                      label: 'Độ dày thời tiết',
                      value: WardrobeCatalog.weatherWeightLabel(
                        item.weatherWeight,
                      )!,
                    ),
                  if (item.occasions.isNotEmpty)
                    _DetailRow(
                      label: 'Dịp phù hợp',
                      value: item.occasions
                          .map(WardrobeCatalog.occasionLabel)
                          .join(', '),
                    ),
                  if (item.details.isNotEmpty)
                    _DetailRow(
                      label: 'Chi tiết',
                      value: item.details.join(' · '),
                    ),
                  if (item.styleTags.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final tag in item.styleTags)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: colors.softStone,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              tag,
                              style: textTheme.labelMedium?.copyWith(
                                color: colors.charcoalInk,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StatColumn extends StatelessWidget {
  const _StatColumn({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: Column(
          children: [
            Text(
              label,
              style: textTheme.labelSmall,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 4),
            Text(
              value,
              textAlign: TextAlign.center,
              style: ClosetTypography.tabular(textTheme.titleMedium),
            ),
          ],
        ),
      ),
    );
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;
    final isLargeText = MediaQuery.textScalerOf(context).scale(1) >= 1.5;
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: isLargeText
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: textTheme.bodySmall?.copyWith(color: colors.warmUmber),
                  ),
                  const SizedBox(height: 2),
                  Text(value, style: textTheme.bodyMedium),
                ],
              )
            : Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 124,
                    child: Text(
                      label,
                      style: textTheme.bodySmall?.copyWith(color: colors.warmUmber),
                    ),
                  ),
                  Expanded(child: Text(value, style: textTheme.bodyMedium)),
                ],
              ),
      ),
    );
  }
}

class _DetailGarmentImage extends StatelessWidget {
  const _DetailGarmentImage({required this.item});

  final GarmentItem item;

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    final label = 'Ảnh ${item.name}';
    Widget fallback() => Semantics(
      image: true,
      label: label,
      excludeSemantics: true,
      child: Center(
        child: Icon(
          Icons.checkroom_outlined,
          size: 56,
          color: colors.parchmentOutline,
        ),
      ),
    );

    if (item.imageUrl != null && item.imageUrl!.isNotEmpty) {
      return Image.network(
        item.imageUrl!,
        fit: BoxFit.contain,
        semanticLabel: label,
        errorBuilder: (_, _, _) => fallback(),
      );
    }
    if (item.localAssetPath != null && item.localAssetPath!.isNotEmpty) {
      return Image.asset(
        item.localAssetPath!,
        fit: BoxFit.contain,
        semanticLabel: label,
        errorBuilder: (_, _, _) => fallback(),
      );
    }
    return fallback();
  }
}
