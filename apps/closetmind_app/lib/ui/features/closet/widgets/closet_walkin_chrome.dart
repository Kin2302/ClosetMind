import 'package:flutter/material.dart';

import '../../../../data/services/closet_api_client.dart';
import '../../../../data/services/server_config_store.dart';
import '../../../../domain/models/garment_item.dart';
import '../../../core/theme/closet_colors.dart';
import '../../../core/theme/closet_typography.dart';
import '../../../core/widgets/server_config_sheet.dart';
import '../../../core/widgets/tactile_button.dart';
import 'atelier_cabinet_catalog.dart';

class ClosetWalkinTopBar extends StatelessWidget {
  const ClosetWalkinTopBar({
    super.key,
    required this.weatherPill,
    required this.hasSampleItems,
    required this.isMutating,
    required this.greetingName,
    required this.photoUrl,
    required this.onRefreshWeather,
    required this.onClearSamples,
    required this.onOpenSearch,
    required this.onAccountTap,
  });

  final String? weatherPill;
  final bool hasSampleItems;
  final bool isMutating;
  final String greetingName;
  final String? photoUrl;
  final VoidCallback onRefreshWeather;
  final VoidCallback onClearSamples;
  final VoidCallback onOpenSearch;
  final VoidCallback onAccountTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;

    return Row(
      children: [
        if (weatherPill != null)
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: Semantics(
                button: true,
                label: 'Thời tiết $weatherPill, chạm để cập nhật',
                child: Material(
                  color: colors.canvas,
                  shape: StadiumBorder(
                    side: BorderSide(color: colors.hairlineSand),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: onRefreshWeather,
                    child: ExcludeSemantics(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 48),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.wb_sunny_outlined,
                                size: 16,
                                color: colors.deepTerracottaInk,
                              ),
                              const SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  weatherPill!,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: ClosetTypography.tabular(
                                    textTheme.labelMedium,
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
            ),
          )
        else
          const Spacer(),
        if (hasSampleItems) ...[
          Semantics(
            button: true,
            enabled: !isMutating,
            child: Material(
              key: const Key('clear_sample_button'),
              color: colors.terracottaWash,
              shape: StadiumBorder(
                side: BorderSide(
                  color: colors.terracotta.withValues(alpha: 0.45),
                ),
              ),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: isMutating ? null : onClearSamples,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Center(
                      child: Text(
                        'Đồ mẫu · Xóa',
                        style: textTheme.labelMedium?.copyWith(
                          color: colors.deepTerracottaInk,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 4),
        ],
        IconButton(
          key: const Key('closet_search_toggle_button'),
          tooltip: 'Tìm kiếm và xem toàn bộ tủ',
          onPressed: onOpenSearch,
          icon: Icon(Icons.search_rounded, color: colors.charcoalInk),
        ),
        ClosetAccountAvatarButton(
          greetingName: greetingName,
          photoUrl: photoUrl,
          onTap: onAccountTap,
        ),
      ],
    );
  }
}

class ClosetAccountAvatarButton extends StatelessWidget {
  const ClosetAccountAvatarButton({
    super.key,
    required this.greetingName,
    required this.photoUrl,
    required this.onTap,
  });

  final String greetingName;
  final String? photoUrl;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;

    return Semantics(
      button: true,
      label: 'Tài khoản',
      child: Tooltip(
        message: 'Tài khoản',
        excludeFromSemantics: true,
        child: InkResponse(
          key: const Key('account_avatar_button'),
          onTap: onTap,
          radius: 24,
          child: ExcludeSemantics(
            child: SizedBox(
              width: 48,
              height: 48,
              child: Center(
                child: CircleAvatar(
                  radius: 18,
                  backgroundColor: colors.softStone,
                  backgroundImage: photoUrl != null && photoUrl!.isNotEmpty
                      ? NetworkImage(photoUrl!)
                      : null,
                  child: photoUrl == null || photoUrl!.isEmpty
                      ? Text(
                          greetingName.isNotEmpty
                              ? greetingName[0].toUpperCase()
                              : 'C',
                          style: textTheme.labelLarge,
                        )
                      : null,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class ClosetQuickJumpStrip extends StatelessWidget {
  const ClosetQuickJumpStrip({
    super.key,
    required this.activeIndex,
    required this.groupedItems,
    required this.onSelect,
  });

  final int activeIndex;
  final Map<String, List<GarmentItem>> groupedItems;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);

    Widget buildButton(int i) {
      final spec = AtelierCabinetCatalog.cabinets[i];
      final isActive = i == activeIndex;
      final count = groupedItems[spec.category]?.length ?? 0;

      return Semantics(
        selected: isActive,
        button: true,
        label: '${spec.label}, $count món',
        child: Tooltip(
          message: spec.label,
          child: Material(
            key: Key('quick_jump_${spec.category}'),
            type: MaterialType.transparency,
            child: InkWell(
              onTap: () => onSelect(i),
              borderRadius: BorderRadius.circular(14),
              child: ExcludeSemantics(
                child: SizedBox(
                  width: 48,
                  height: 52,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      AnimatedContainer(
                        duration: disableAnimations
                            ? Duration.zero
                            : const Duration(milliseconds: 180),
                        width: 38,
                        height: 38,
                        decoration: BoxDecoration(
                          color: isActive
                              ? colors.terracotta
                              : Colors.transparent,
                          shape: BoxShape.circle,
                        ),
                        child: Center(
                          child: AtelierCategoryGlyph(
                            category: spec.category,
                            color: isActive ? colors.canvas : colors.warmUmber,
                            size: 20,
                          ),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Container(
                        width: 5,
                        height: 5,
                        decoration: BoxDecoration(
                          color: isActive
                              ? colors.terracotta
                              : colors.hairlineSand,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 336) {
          return SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (var i = 0; i < AtelierCabinetCatalog.cabinets.length; i++)
                  buildButton(i),
              ],
            ),
          );
        }
        return Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            for (var i = 0; i < AtelierCabinetCatalog.cabinets.length; i++)
              buildButton(i),
          ],
        );
      },
    );
  }
}

class ClosetAddGarmentFab extends StatelessWidget {
  const ClosetAddGarmentFab({super.key, required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    return Semantics(
      button: true,
      label: 'Thêm món đồ mới',
      child: Tooltip(
        message: 'Thêm món đồ mới',
        child: Container(
          width: 56,
          height: 56,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            boxShadow: [
              BoxShadow(
                color: colors.charcoalInk.withValues(alpha: 0.16),
                blurRadius: 16,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Material(
            key: const Key('closet_add_fab'),
            color: colors.terracotta,
            shape: const CircleBorder(),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: onPressed,
              child: ExcludeSemantics(
                child: Center(
                  child: Icon(
                    Icons.add_rounded,
                    size: 26,
                    color: colors.canvas,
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

class OakFloorPainter extends CustomPainter {
  const OakFloorPainter({
    required this.plankColor,
    required this.baseboardColor,
    required this.inkColor,
  });

  final Color plankColor;
  final Color baseboardColor;
  final Color inkColor;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(
      Rect.fromLTWH(0, 0, size.width, 8),
      Paint()..color = baseboardColor,
    );
    canvas.drawRect(
      Rect.fromLTWH(0, 8, size.width, size.height - 8),
      Paint()..color = plankColor,
    );
    final linePaint = Paint()
      ..color = inkColor.withValues(alpha: 0.35)
      ..strokeWidth = 1;
    canvas.drawLine(const Offset(0, 8), Offset(size.width, 8), linePaint);
    canvas.drawLine(
      Offset(0, size.height * 0.62),
      Offset(size.width, size.height * 0.62),
      linePaint,
    );
  }

  @override
  bool shouldRepaint(OakFloorPainter oldDelegate) => false;
}

class ClosetErrorBanner extends StatelessWidget {
  const ClosetErrorBanner({
    super.key,
    required this.message,
    required this.onDismiss,
  });

  final String message;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;

    return Semantics(
      container: true,
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
        decoration: BoxDecoration(
          color: colors.crimsonContainer,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            Icon(Icons.error_outline_rounded, size: 18, color: colors.crimson),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                message,
                style: textTheme.bodySmall?.copyWith(color: colors.crimson),
              ),
            ),
            if (kAllowServerUrlOverride &&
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
              tooltip: 'Đóng thông báo lỗi',
              onPressed: onDismiss,
              icon: Icon(Icons.close_rounded, size: 18, color: colors.crimson),
            ),
          ],
        ),
      ),
    );
  }
}

class ClosetEmptyWardrobeCard extends StatelessWidget {
  const ClosetEmptyWardrobeCard({
    super.key,
    required this.isBusy,
    required this.onAddFirst,
    this.onSeedSample,
  });

  final bool isBusy;
  final VoidCallback onAddFirst;
  final VoidCallback? onSeedSample;

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Container(
        key: const Key('empty_wardrobe_card'),
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
        decoration: BoxDecoration(
          color: colors.canvas.withValues(alpha: 0.96),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: colors.hairlineSand),
          boxShadow: [
            BoxShadow(
              color: colors.charcoalInk.withValues(alpha: 0.08),
              blurRadius: 18,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Semantics(
              header: true,
              child: Text(
                'Tủ đồ của bạn đang trống',
                style: textTheme.headlineMedium,
                textAlign: TextAlign.center,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Thêm món đầu tiên hoặc chọn nhanh tủ đồ mẫu Nam / Nữ.',
              style: textTheme.bodySmall?.copyWith(color: colors.warmUmber),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 12),
            TactileButton(
              key: const Key('empty_add_garment_button'),
              label: 'Chụp / Thêm món đầu tiên',
              icon: const Icon(Icons.add_a_photo_outlined),
              variant: ClosetButtonVariant.primary,
              expanded: true,
              onPressed: isBusy ? null : onAddFirst,
            ),
            if (onSeedSample != null) ...[
              const SizedBox(height: 8),
              TactileButton(
                key: const Key('empty_seed_sample_button'),
                label: 'Dùng thử với tủ đồ mẫu',
                icon: const Icon(Icons.auto_awesome_outlined),
                variant: ClosetButtonVariant.secondary,
                expanded: true,
                onPressed: isBusy ? null : onSeedSample,
              ),
            ],
          ],
        ),
      ),
    );
  }
}
