import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../../data/services/closet_api_client.dart';
import '../../../../data/services/server_config_store.dart';
import '../../../../domain/models/planner_models.dart';
import '../../../core/theme/atelier_motion.dart';
import '../../../core/theme/closet_colors.dart';
import '../../../core/widgets/atelier_illustration_slot.dart';
import '../../../core/widgets/server_config_sheet.dart';
import '../../../core/widgets/tactile_button.dart';
import '../view_models/planner_view_model.dart';

void showPlannerRationaleSheet(BuildContext context, WeeklyDayPlan day) {
  final colors = context.closetColors;
  final textTheme = Theme.of(context).textTheme;
  final look = day.look;

  showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    showDragHandle: true,
    builder: (sheetContext) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              header: true,
              child: Text(
                day.isManuallyEdited
                    ? 'Bộ phối do bạn tự chỉnh'
                    : 'Gợi ý từ Stylist AI',
                style: textTheme.headlineMedium,
              ),
            ),
            const SizedBox(height: 12),
            if (day.isManuallyEdited)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: colors.softStone,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Text(
                  'Bạn đã thay đổi món trong bộ này nên lời giải thích AI trước đó đã được ẩn để tránh lệch thông tin.',
                  style: textTheme.bodyMedium,
                ),
              )
            else if (look.explanation.isNotEmpty || look.styleBadges.isNotEmpty)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: colors.terracottaWash,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (look.explanation.isNotEmpty)
                      Text(
                        look.explanation,
                        style: textTheme.bodyLarge?.copyWith(
                          color: colors.deepTerracottaInk,
                        ),
                      ),
                    if (look.styleBadges.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final badge in look.styleBadges)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: colors.canvas,
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(
                                  color: colors.terracotta.withValues(
                                    alpha: 0.45,
                                  ),
                                ),
                              ),
                              child: Text(
                                badge,
                                style: textTheme.labelMedium?.copyWith(
                                  color: colors.deepTerracottaInk,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ],
                ),
              )
            else
              Text(
                'Chưa có giải thích chi tiết cho bộ phối này.',
                style: textTheme.bodyMedium,
              ),
            if (day.hasAdjacentRepeat) ...[
              const SizedBox(height: 10),
              Row(
                children: [
                  Icon(Icons.info_outline, size: 16, color: colors.warmUmber),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Có món chính giống ngày kề bên vì tủ còn ít lựa chọn.',
                      style: textTheme.bodySmall,
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    ),
  );
}

class PlannerHeaderCircleButton extends StatelessWidget {
  const PlannerHeaderCircleButton({
    super.key,
    required this.tooltip,
    required this.icon,
    required this.onPressed,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    return Semantics(
      button: true,
      label: tooltip,
      child: Tooltip(
        message: tooltip,
        excludeFromSemantics: true,
        child: Material(
          color: colors.warmPebble,
          shape: CircleBorder(
            side: BorderSide(color: colors.hairlineSand),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onPressed,
            child: SizedBox(
              width: 48,
              height: 48,
              child: Icon(icon, size: 22, color: colors.charcoalInk),
            ),
          ),
        ),
      ),
    );
  }
}

class PlannerGeneratingStage extends StatelessWidget {
  const PlannerGeneratingStage({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;
    return Semantics(
      key: const Key('planner_loading_stage'),
      container: true,
      liveRegion: true,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
        decoration: BoxDecoration(
          color: colors.canvas,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: colors.hairlineSand),
        ),
        child: Column(
          children: [
            const AtelierIllustrationSlot(
              scene: AtelierScene.weeklyLoading,
              size: 196,
            ),
            const SizedBox(height: 16),
            Text(
              'Đang soạn đồ cho tuần mới...',
              style: textTheme.headlineMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 6),
            Text(
              'Chọn trang phục hợp thời tiết và gu của bạn.',
              style: textTheme.bodySmall,
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}

class PlannerEmptyStage extends StatelessWidget {
  const PlannerEmptyStage({
    super.key,
    required this.onOpenConfig,
    required this.onOpenQuick,
  });

  final VoidCallback onOpenConfig;
  final VoidCallback onOpenQuick;

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: colors.canvas,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: colors.hairlineSand),
      ),
      child: Column(
        children: [
          const AtelierIllustrationSlot(
            scene: AtelierScene.weeklyLoading,
            size: 148,
            animate: false,
          ),
          const SizedBox(height: 12),
          Semantics(
            header: true,
            child: Text('Chưa có lịch tuần', style: textTheme.headlineMedium),
          ),
          const SizedBox(height: 14),
          TactileButton(
            key: const Key('empty_open_config_button'),
            label: 'Tạo lịch tuần',
            icon: const Icon(Icons.calendar_month_outlined),
            expanded: true,
            onPressed: onOpenConfig,
          ),
          const SizedBox(height: 10),
          TactileButton(
            label: 'Phối nhanh hôm nay',
            icon: const Icon(Icons.auto_awesome_outlined),
            variant: ClosetButtonVariant.aiAccent,
            expanded: true,
            onPressed: onOpenQuick,
          ),
        ],
      ),
    );
  }
}

class PlannerMessageBanner extends StatelessWidget {
  const PlannerMessageBanner({
    super.key,
    required this.message,
    required this.onDismiss,
    this.isError = false,
  });

  final String message;
  final bool isError;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 4, 4, 4),
      decoration: BoxDecoration(
        color: isError ? colors.crimsonContainer : colors.terracottaWash,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              container: true,
              liveRegion: true,
              child: Text(
                message,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: isError ? colors.crimson : colors.deepTerracottaInk,
                ),
              ),
            ),
          ),
          if (kAllowServerUrlOverride &&
              isError &&
              ClosetApiClient.isConnectionErrorMessage(message))
            TextButton(
              key: const Key('banner_change_ip_button'),
              style: TextButton.styleFrom(
                minimumSize: const Size(48, 48),
                foregroundColor: colors.crimson,
              ),
              onPressed: () => showServerConfigSheet(context),
              child: const Text('Đổi IP'),
            ),
          IconButton(
            tooltip: 'Đóng thông báo',
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            onPressed: onDismiss,
            icon: const Icon(Icons.close_rounded, size: 18),
          ),
        ],
      ),
    );
  }
}

class PlannerNeedMoreGarments extends StatelessWidget {
  const PlannerNeedMoreGarments({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.softStone,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(
              'Tủ đồ chưa đủ để phối',
              style: textTheme.headlineMedium,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Cần ít nhất 1 Áo + 1 Quần/Chân váy, hoặc 1 Váy liền + 1 Giày.',
            style: textTheme.bodyMedium,
          ),
          const SizedBox(height: 14),
          TactileButton(
            key: const Key('planner_add_garment_button'),
            label: 'Thêm đồ vào tủ',
            icon: const Icon(Icons.add_rounded),
            onPressed: () => context.push('/closet/add'),
          ),
        ],
      ),
    );
  }
}

class PlannerModeSwitcher extends StatelessWidget {
  const PlannerModeSwitcher({
    super.key,
    required this.mode,
    required this.onSelect,
  });

  final PlannerMode mode;
  final ValueChanged<PlannerMode> onSelect;

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: colors.warmPebble,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: colors.hairlineSand),
      ),
      child: Row(
        children: [
          _ModeTabButton(
            key: const Key('planner_mode_weekly'),
            icon: Icons.calendar_today_outlined,
            label: 'Lịch tuần',
            selected: mode == PlannerMode.weekly,
            onTap: () {
              if (mode != PlannerMode.weekly) AtelierHaptics.selection();
              onSelect(PlannerMode.weekly);
            },
          ),
          _ModeTabButton(
            key: const Key('planner_mode_travel'),
            icon: Icons.luggage_outlined,
            label: 'Vali du lịch',
            selected: mode == PlannerMode.travel,
            onTap: () {
              if (mode != PlannerMode.travel) AtelierHaptics.selection();
              onSelect(PlannerMode.travel);
            },
          ),
        ],
      ),
    );
  }
}

class _ModeTabButton extends StatelessWidget {
  const _ModeTabButton({
    super.key,
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;
    return Expanded(
      child: Semantics(
        button: true,
        selected: selected,
        label: label,
        child: Material(
          color: selected ? colors.espressoBlack : Colors.transparent,
          borderRadius: BorderRadius.circular(999),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: ExcludeSemantics(
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        icon,
                        size: 17,
                        color: selected ? colors.canvas : colors.warmUmber,
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: textTheme.labelLarge?.copyWith(
                            color: selected ? colors.canvas : colors.charcoalInk,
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
