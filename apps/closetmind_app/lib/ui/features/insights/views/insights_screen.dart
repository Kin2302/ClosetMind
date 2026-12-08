import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../../domain/models/garment_item.dart';
import '../../../../domain/models/wardrobe_catalog.dart';
import '../../../../domain/models/wardrobe_insights.dart';
import '../../../core/theme/closet_colors.dart';
import '../../../core/theme/closet_typography.dart';
import '../../../core/widgets/tactile_button.dart';
import '../../closet/view_models/closet_view_model.dart';
import '../../planner/view_models/planner_view_model.dart';
import '../widgets/utilization_ring_card.dart';

class InsightsScreen extends StatelessWidget {
  const InsightsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final items = context.watch<ClosetViewModel>().items;
    final insights = WardrobeInsights.compute(items);
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;
    final bottomPadding = MediaQuery.paddingOf(context).bottom;

    return SafeArea(
      bottom: false,
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(20, 14, 20, bottomPadding + 130),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              header: true,
              child: Text('Thống kê tủ đồ', style: textTheme.headlineLarge),
            ),
            const SizedBox(height: 4),
            Text(
              'Theo dõi mức độ khai thác tủ đồ và tối ưu thời trang bền vững.',
              style: textTheme.bodySmall,
            ),
            const SizedBox(height: 16),
            if (insights.totalItems == 0)
              _EmptyInsightsCard(onGoCloset: () => context.go('/closet'))
            else ...[
              UtilizationRingCard(insights: insights),
              const SizedBox(height: 22),
              _SectionHeader(
                title: 'Món ít dùng / bị lãng quên',
                subtitle: insights.forgottenItems.isEmpty
                    ? null
                    : '${insights.staleOver30DaysCount} món ≥ 30 ngày · ${insights.neverWornCount} món chưa mặc lần nào',
              ),
              const SizedBox(height: 10),
              if (insights.forgottenItems.isEmpty)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: colors.sageMist,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Text(
                    'Tuyệt vời! Mọi món trong tủ đều đã được bạn mặc trong 30 ngày gần đây.',
                    style: textTheme.bodyMedium?.copyWith(color: colors.deepSage),
                  ),
                )
              else
                Builder(
                  builder: (context) {
                    final scale = MediaQuery.textScalerOf(context).scale(1);
                    final carouselHeight = 228 + (scale - 1.0).clamp(0.0, 1.5) * 90;
                    return SizedBox(
                      height: carouselHeight,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: insights.forgottenItems.length,
                        separatorBuilder: (_, _) => const SizedBox(width: 12),
                        itemBuilder: (context, index) {
                          final entry = insights.forgottenItems[index];
                          return _ForgottenGarmentCard(
                            entry: entry,
                            onPlanNow: () {
                              context
                                  .read<PlannerViewModel>()
                                  .requestQuickSuggestionForGarment(entry.item);
                              context.go('/planner');
                            },
                          );
                        },
                      ),
                    );
                  },
                ),
              const SizedBox(height: 22),
              if (insights.costPerWearItems.isNotEmpty) ...[
                _SectionHeader(
                  title: 'Chi phí mỗi lần mặc',
                  subtitle: 'Dựa trên ${insights.pricedItemsCount} món có ghi giá mua',
                ),
                const SizedBox(height: 10),
                _CostPerWearCard(insights: insights),
                const SizedBox(height: 22),
              ],
              const _SectionHeader(title: 'Phân bổ màu sắc & nhóm đồ'),
              const SizedBox(height: 10),
              _DistributionCard(insights: insights),
            ],
          ],
        ),
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title, this.subtitle});

  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text(title, style: textTheme.headlineMedium),
        ),
        if (subtitle != null) ...[
          const SizedBox(height: 2),
          Text(subtitle!, style: ClosetTypography.tabular(textTheme.bodySmall)),
        ],
      ],
    );
  }
}

class _EmptyInsightsCard extends StatelessWidget {
  const _EmptyInsightsCard({required this.onGoCloset});

  final VoidCallback onGoCloset;

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: colors.softStone,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text('Chưa có dữ liệu thống kê', style: textTheme.headlineMedium),
          ),
          const SizedBox(height: 6),
          Text(
            'Hãy thêm món đồ vào tủ hoặc dùng thử tủ đồ mẫu để xem thống kê khai thác.',
            style: textTheme.bodyMedium,
          ),
          const SizedBox(height: 14),
          TactileButton(
            key: const Key('insights_empty_go_closet'),
            label: 'Mở tủ đồ',
            icon: const Icon(Icons.checkroom_outlined),
            onPressed: onGoCloset,
          ),
        ],
      ),
    );
  }
}

class _ForgottenGarmentCard extends StatelessWidget {
  const _ForgottenGarmentCard({
    required this.entry,
    required this.onPlanNow,
  });

  final ForgottenGarmentEntry entry;
  final VoidCallback onPlanNow;

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;
    final scale = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.8);
    final cardWidth = 172 + (scale - 1.0) * 32;
    final badgeText = entry.isNeverWorn
        ? 'Chưa mặc lần nào'
        : '${entry.daysSinceLastWorn} ngày chưa mặc';

    return Container(
      width: cardWidth,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: colors.canvas,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colors.hairlineSand),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: ColoredBox(
                color: colors.softStone,
                child: Center(child: _ItemImage(item: entry.item)),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            entry.item.name,
            maxLines: scale >= 1.3 ? 2 : 1,
            overflow: TextOverflow.ellipsis,
            style: textTheme.titleSmall,
          ),
          const SizedBox(height: 4),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: colors.terracottaWash,
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              badgeText,
              maxLines: scale >= 1.4 ? 2 : 1,
              overflow: TextOverflow.ellipsis,
              style: ClosetTypography.tabular(
                textTheme.labelSmall?.copyWith(color: colors.deepTerracottaInk),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Semantics(
            button: true,
            label: 'Phối ngay ${entry.item.name}',
            excludeSemantics: true,
            child: TactileButton(
              key: Key('plan_now_${entry.item.id}'),
              label: 'Phối ngay',
              variant: ClosetButtonVariant.aiAccent,
              expanded: true,
              onPressed: onPlanNow,
            ),
          ),
        ],
      ),
    );
  }
}

class _CostPerWearCard extends StatelessWidget {
  const _CostPerWearCard({required this.insights});

  final WardrobeInsights insights;

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;
    final isLargeText = MediaQuery.textScalerOf(context).scale(1) >= 1.5;
    final visibleEntries = insights.costPerWearItems.take(4).toList(growable: false);
    final avgCpw = insights.averageCostPerWear;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.canvas,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: colors.hairlineSand),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            decoration: BoxDecoration(
              color: avgCpw != null ? colors.sageMist : colors.softStone,
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              avgCpw != null
                  ? 'Trung bình: ${WardrobeCatalog.formatVnd(avgCpw)} / lần'
                  : 'Chưa có món có giá nào được mặc',
              style: ClosetTypography.tabular(
                textTheme.labelMedium?.copyWith(
                  color: avgCpw != null ? colors.deepSage : colors.warmUmber,
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          for (var i = 0; i < visibleEntries.length; i++) ...[
            if (i > 0) Divider(height: 18, color: colors.hairlineSand),
            _CostPerWearRow(
              entry: visibleEntries[i],
              isLargeText: isLargeText,
            ),
          ],
        ],
      ),
    );
  }
}

class _CostPerWearRow extends StatelessWidget {
  const _CostPerWearRow({
    required this.entry,
    required this.isLargeText,
  });

  final CostPerWearEntry entry;
  final bool isLargeText;

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;
    final wearText = entry.isUnworn
        ? 'Chưa mặc lần nào'
        : 'Đã mặc ${entry.item.wearCount} lần';
    final valueText = entry.isUnworn
        ? 'Chưa mặc · ${WardrobeCatalog.formatVnd(entry.price)}'
        : '${WardrobeCatalog.formatVnd(entry.costPerWear)} / lần';
    final valueStyle = ClosetTypography.tabular(
      textTheme.labelLarge?.copyWith(
        color: entry.isUnworn ? colors.deepTerracottaInk : colors.deepSage,
      ),
    );

    return MergeSemantics(
      child: isLargeText
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(entry.item.name, style: textTheme.titleSmall),
                const SizedBox(height: 2),
                Text(
                  wearText,
                  style: ClosetTypography.tabular(
                    textTheme.bodySmall?.copyWith(color: colors.warmUmber),
                  ),
                ),
                const SizedBox(height: 4),
                Text(valueText, style: valueStyle),
              ],
            )
          : Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        entry.item.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.titleSmall,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        wearText,
                        style: ClosetTypography.tabular(
                          textTheme.bodySmall?.copyWith(color: colors.warmUmber),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Text(valueText, style: valueStyle),
              ],
            ),
    );
  }
}

class _DistributionCard extends StatelessWidget {
  const _DistributionCard({required this.insights});

  final WardrobeInsights insights;

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.canvas,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: colors.hairlineSand),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Màu sắc trong tủ', style: textTheme.labelLarge),
          const SizedBox(height: 8),
          if (insights.colorShares.isEmpty)
            Text('Chưa có thông tin màu sắc.', style: textTheme.bodySmall)
          else ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: SizedBox(
                height: 12,
                child: Row(
                  children: [
                    for (final entry in insights.colorShares)
                      Expanded(
                        flex: (entry.ratio * 1000).round().clamp(1, 1000),
                        child: ColoredBox(
                          color: WardrobeCatalog.colorSwatch(entry.colorCode),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 10,
              runSpacing: 6,
              children: [
                for (final entry in insights.colorShares.take(6))
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 10,
                        height: 10,
                        decoration: BoxDecoration(
                          color: WardrobeCatalog.colorSwatch(entry.colorCode),
                          shape: BoxShape.circle,
                          border: Border.all(color: colors.hairlineSand),
                        ),
                      ),
                      const SizedBox(width: 5),
                      Flexible(
                        child: Text(
                          '${WardrobeCatalog.colorLabel(entry.colorCode)} (${(entry.ratio * 100).round()}%)',
                          style: ClosetTypography.tabular(textTheme.bodySmall),
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ],
          const SizedBox(height: 16),
          Text('Nhóm món đồ', style: textTheme.labelLarge),
          const SizedBox(height: 8),
          for (final cat in insights.categoryShares) ...[
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: MergeSemantics(
                child: Row(
                  children: [
                    ConstrainedBox(
                      constraints: const BoxConstraints(minWidth: 88, maxWidth: 112),
                      child: Text(
                        WardrobeCatalog.categoryLabel(cat.categoryCode),
                        style: textTheme.bodySmall,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: ExcludeSemantics(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(999),
                          child: LinearProgressIndicator(
                            value: cat.ratio,
                            minHeight: 8,
                            backgroundColor: colors.softStone,
                            color: colors.espressoBlack,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    ConstrainedBox(
                      constraints: const BoxConstraints(minWidth: 32),
                      child: Text(
                        '${cat.count}',
                        textAlign: TextAlign.right,
                        style: ClosetTypography.tabular(textTheme.labelMedium),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _ItemImage extends StatelessWidget {
  const _ItemImage({required this.item});

  final GarmentItem item;

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    if (item.imageUrl != null && item.imageUrl!.isNotEmpty) {
      return Image.network(
        item.imageUrl!,
        fit: BoxFit.contain,
        excludeFromSemantics: true,
        errorBuilder: (_, _, _) =>
            Icon(Icons.checkroom_outlined, color: colors.parchmentOutline),
      );
    }
    if (item.localAssetPath != null && item.localAssetPath!.isNotEmpty) {
      return Image.asset(
        item.localAssetPath!,
        fit: BoxFit.contain,
        excludeFromSemantics: true,
        errorBuilder: (_, _, _) =>
            Icon(Icons.checkroom_outlined, color: colors.parchmentOutline),
      );
    }
    return Icon(Icons.checkroom_outlined, color: colors.parchmentOutline);
  }
}
