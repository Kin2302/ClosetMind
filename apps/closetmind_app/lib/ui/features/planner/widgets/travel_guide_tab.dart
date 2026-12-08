import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../domain/models/travel_packing_models.dart';
import '../../../core/theme/closet_colors.dart';

class TravelGuideTab extends StatelessWidget {
  const TravelGuideTab({
    super.key,
    required this.plan,
    required this.agentTraceExpanded,
    required this.onToggleAgentTrace,
  });

  final TravelPackingPlan plan;
  final bool agentTraceExpanded;
  final VoidCallback onToggleAgentTrace;

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (plan.vibeSummary.isNotEmpty) ...[
          Container(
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
                Semantics(
                  header: true,
                  child: Text('Tổng quan điểm đến', style: textTheme.titleSmall),
                ),
                const SizedBox(height: 6),
                Text(plan.vibeSummary, style: textTheme.bodyMedium),
              ],
            ),
          ),
          const SizedBox(height: 10),
        ],
        if (plan.dressEtiquette != null && plan.dressEtiquette!.isNotEmpty) ...[
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: colors.terracottaWash,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: colors.terracotta.withValues(alpha: 0.45),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    'Lưu ý trang phục & văn hóa',
                    style: textTheme.titleSmall?.copyWith(
                      color: colors.deepTerracottaInk,
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  plan.dressEtiquette!,
                  style: textTheme.bodyMedium?.copyWith(
                    color: colors.charcoalInk,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
        ],
        if (plan.concepts.isNotEmpty ||
            (plan.userNeeds != null && plan.userNeeds!.isNotEmpty) ||
            plan.packingMode.isNotEmpty) ...[
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              TravelInfoPill(
                icon: Icons.luggage_outlined,
                label: 'Chế độ: ${packingModeLabel(plan.packingMode)}',
                bg: colors.terracottaWash,
                fg: colors.deepTerracottaInk,
              ),
              for (final concept in plan.concepts)
                TravelInfoPill(
                  icon: Icons.style_outlined,
                  label: concept,
                  bg: colors.warmPebble,
                  fg: colors.charcoalInk,
                ),
              if (plan.userNeeds != null && plan.userNeeds!.isNotEmpty)
                TravelInfoPill(
                  icon: Icons.notes_rounded,
                  label: plan.userNeeds!,
                  bg: colors.softStone,
                  fg: colors.warmUmber,
                ),
            ],
          ),
          const SizedBox(height: 10),
        ],
        if (plan.travelProfile != null && !plan.travelProfile!.isEmpty) ...[
          _TravelProfileCard(profile: plan.travelProfile!),
          const SizedBox(height: 10),
        ],
        if (plan.packingTips.isNotEmpty) ...[
          Container(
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
                Semantics(
                  header: true,
                  child: Text('Mẹo xếp đồ gọn nhẹ', style: textTheme.titleSmall),
                ),
                const SizedBox(height: 8),
                for (final tip in plan.packingTips)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '• ',
                          style: textTheme.bodyMedium?.copyWith(
                            color: colors.deepTerracottaInk,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Expanded(child: Text(tip, style: textTheme.bodyMedium)),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 10),
        ],
        if (plan.sources.isNotEmpty) ...[
          Semantics(
            header: true,
            child: Text('Nguồn tham khảo', style: textTheme.labelLarge),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final src in plan.sources)
                ActionChip(
                  avatar: const Icon(Icons.link_rounded, size: 16),
                  label: Text(src.title),
                  onPressed: () async {
                    await Clipboard.setData(ClipboardData(text: src.url));
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context)
                      ..hideCurrentSnackBar()
                      ..showSnackBar(
                        SnackBar(content: Text('Đã sao chép link: ${src.title}')),
                      );
                  },
                ),
            ],
          ),
          const SizedBox(height: 10),
        ],
        if (plan.agentSteps.isNotEmpty)
          Container(
            decoration: BoxDecoration(
              color: colors.softStone.withValues(alpha: 0.7),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: colors.hairlineSand),
            ),
            child: Column(
              children: [
                Semantics(
                  button: true,
                  expanded: agentTraceExpanded,
                  child: InkWell(
                    key: const Key('travel_agent_trace_toggle'),
                    borderRadius: BorderRadius.circular(14),
                    onTap: onToggleAgentTrace,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      child: Row(
                        children: [
                          ExcludeSemantics(
                            child: Icon(
                              Icons.memory_rounded,
                              size: 18,
                              color: colors.warmUmber,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Xem quy trình AI xử lý (${plan.agentSteps.length} bước)',
                              style: textTheme.bodySmall?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          ExcludeSemantics(
                            child: Icon(
                              agentTraceExpanded
                                  ? Icons.expand_less_rounded
                                  : Icons.expand_more_rounded,
                              color: colors.warmUmber,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                if (agentTraceExpanded) ...[
                  Divider(height: 1, color: colors.hairlineSand),
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      children: [
                        for (final step in plan.agentSteps)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Icon(
                                  step.status == 'ok'
                                      ? Icons.check_circle_outline_rounded
                                      : Icons.info_outline_rounded,
                                  size: 16,
                                  color: step.status == 'ok'
                                      ? colors.deepSage
                                      : colors.warmUmber,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        '${step.titleVi} (${step.latencyMs}ms)',
                                        style: textTheme.labelMedium,
                                      ),
                                      if (step.summaryVi.isNotEmpty)
                                        Text(
                                          step.summaryVi,
                                          style: textTheme.bodySmall,
                                        ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
      ],
    );
  }
}

class TravelInfoPill extends StatelessWidget {
  const TravelInfoPill({
    super.key,
    required this.icon,
    required this.label,
    required this.bg,
    required this.fg,
  });

  final IconData icon;
  final String label;
  final Color bg;
  final Color fg;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: fg),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: textTheme.labelMedium?.copyWith(color: fg),
            ),
          ),
        ],
      ),
    );
  }
}

class _TravelProfileCard extends StatelessWidget {
  const _TravelProfileCard({required this.profile});

  final DestinationTravelProfile profile;

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;

    Widget row(IconData icon, String title, String value) => Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 16, color: colors.deepTerracottaInk),
          const SizedBox(width: 8),
          Expanded(
            child: Text.rich(
              TextSpan(
                style: textTheme.bodyMedium?.copyWith(color: colors.charcoalInk),
                children: [
                  TextSpan(
                    text: '$title: ',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  TextSpan(text: value),
                ],
              ),
            ),
          ),
        ],
      ),
    );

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
          Semantics(
            header: true,
            child: Text('Cẩm nang điểm đến 5 chiều', style: textTheme.titleSmall),
          ),
          if (profile.climateNuance.isNotEmpty)
            row(Icons.thermostat_outlined, 'Khí hậu & độ ẩm', profile.climateNuance),
          if (profile.terrainAndFootwear.isNotEmpty)
            row(Icons.directions_walk_outlined, 'Địa hình & giày', profile.terrainAndFootwear),
          if (profile.culturalDressCode != null && profile.culturalDressCode!.isNotEmpty)
            row(Icons.temple_buddhist_outlined, 'Văn hóa trang phục', profile.culturalDressCode!),
          if (profile.photoPalette.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text('Bảng màu lên ảnh', style: textTheme.labelMedium),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final color in profile.photoPalette)
                  TravelInfoPill(
                    icon: Icons.palette_outlined,
                    label: color,
                    bg: colors.softStone,
                    fg: colors.charcoalInk,
                  ),
              ],
            ),
          ],
          if (profile.essentialHints.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text('Đồ nên mang thêm', style: textTheme.labelMedium),
            const SizedBox(height: 4),
            for (final hint in profile.essentialHints)
              Padding(
                padding: const EdgeInsets.only(top: 3),
                child: Text('• $hint', style: textTheme.bodySmall),
              ),
          ],
        ],
      ),
    );
  }
}
