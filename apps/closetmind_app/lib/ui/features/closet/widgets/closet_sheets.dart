import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../data/seed/sample_garments_seed.dart';
import '../../../../data/services/closet_api_client.dart';
import '../../../../data/services/server_config_store.dart';
import '../../../core/theme/closet_colors.dart';
import '../../../core/theme/closet_typography.dart';
import '../../../core/widgets/server_config_sheet.dart';
import '../../../core/widgets/tactile_button.dart';
import '../../auth/view_models/auth_view_model.dart';
import '../view_models/closet_view_model.dart';

Future<void> confirmClearSampleWardrobeDialog(
  BuildContext context,
  ClosetViewModel vm,
) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('Xóa tủ đồ mẫu?'),
      content: const Text(
        'Toàn bộ món đồ mẫu sẽ được xóa khỏi tủ. Những món đồ thật bạn tự thêm vẫn được giữ nguyên.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: const Text('Hủy'),
        ),
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: Text(
            'Xóa đồ mẫu',
            style: TextStyle(color: context.closetColors.crimson),
          ),
        ),
      ],
    ),
  );
  if (confirmed == true) {
    await vm.clearSampleWardrobe();
  }
}

void showClosetSamplePackSheet(BuildContext context, ClosetViewModel closetVm) {
  final colors = context.closetColors;
  final textTheme = Theme.of(context).textTheme;
  final activePack = closetVm.loadedSamplePack;

  showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    builder: (sheetContext) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: colors.hairlineSand,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            ),
            const SizedBox(height: 18),
            Semantics(
              header: true,
              child: Text(
                'Chọn bộ tủ đồ mẫu',
                style: textTheme.headlineMedium,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Đồ mẫu giúp bạn thử nhanh AI phối đồ và thử đồ ảo. Món đồ thật bạn tự thêm luôn được giữ nguyên.',
              style: textTheme.bodySmall?.copyWith(color: colors.warmUmber),
            ),
            const SizedBox(height: 16),
            for (final option in kSamplePackOptions) ...[
              Material(
                color: activePack == option.id
                    ? colors.sageMist
                    : colors.softStone,
                borderRadius: BorderRadius.circular(16),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  key: Key('sample_pack_option_${option.id.name}'),
                  onTap: () async {
                    Navigator.of(sheetContext).pop();
                    await closetVm.seedSampleWardrobe(pack: option.id);
                  },
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 68),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 14,
                    ),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: activePack == option.id
                            ? colors.deepSage
                            : colors.hairlineSand,
                      ),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      option.label,
                                      style: textTheme.titleMedium,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    '${option.count} món',
                                    style: ClosetTypography.tabular(
                                      textTheme.labelMedium?.copyWith(
                                        color: colors.deepTerracottaInk,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(
                                option.summary,
                                style: textTheme.bodySmall?.copyWith(
                                  color: colors.warmUmber,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 10),
                        if (activePack == option.id)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: colors.deepSage,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              'Đang dùng',
                              style: textTheme.labelSmall?.copyWith(
                                color: colors.canvas,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          )
                        else
                          Icon(
                            Icons.arrow_forward_ios_rounded,
                            size: 16,
                            color: colors.warmUmber,
                          ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 10),
            ],
          ],
        ),
      ),
    ),
  );
}

void showClosetAccountSheet(
  BuildContext context,
  AuthViewModel authVm,
  ClosetViewModel closetVm,
) {
  final colors = context.closetColors;
  final textTheme = Theme.of(context).textTheme;
  final user = authVm.user;
  final canSeedSamples = closetVm.canSeedSampleFor(user?.email);

  showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    builder: (sheetContext) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: colors.hairlineSand,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            ),
            const SizedBox(height: 18),
            Semantics(
              header: true,
              child: Text(
                user?.displayName?.isNotEmpty == true
                    ? user!.displayName!
                    : 'Tài khoản ClosetMind',
                style: textTheme.headlineMedium,
              ),
            ),
            if (user?.email.isNotEmpty == true) ...[
              const SizedBox(height: 4),
              Text(user!.email, style: textTheme.bodySmall),
            ],
            const SizedBox(height: 20),
            if (canSeedSamples) ...[
              TactileButton(
                key: const Key('seed_sample_button'),
                label: closetVm.hasSampleItems
                    ? 'Đổi bộ tủ đồ mẫu (Nam / Nữ)'
                    : 'Nạp tủ đồ mẫu (Nam / Nữ)',
                icon: const Icon(Icons.auto_awesome_outlined),
                variant: ClosetButtonVariant.aiAccent,
                expanded: true,
                onPressed: () {
                  Navigator.of(sheetContext).pop();
                  showClosetSamplePackSheet(context, closetVm);
                },
              ),
              const SizedBox(height: 10),
            ],
            if (kAllowServerUrlOverride)
              Builder(
                builder: (btnCtx) {
                  final currentUrl = context.read<ClosetApiClient>().baseUrl;
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      TactileButton(
                        key: const Key('open_server_config_button'),
                        label: 'Cấu hình máy chủ (LAN / Dev)',
                        icon: const Icon(Icons.dns_outlined),
                        variant: ClosetButtonVariant.secondary,
                        expanded: true,
                        onPressed: () {
                          Navigator.of(sheetContext).pop();
                          showServerConfigSheet(context);
                        },
                      ),
                      const SizedBox(height: 4),
                      Text(
                        currentUrl,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: ClosetTypography.tabular(
                          textTheme.bodySmall?.copyWith(color: colors.warmUmber),
                        ),
                      ),
                    ],
                  );
                },
              ),
            const SizedBox(height: 12),
            TactileButton(
              label: 'Đăng xuất',
              icon: const Icon(Icons.logout_rounded),
              variant: ClosetButtonVariant.destructive,
              expanded: true,
              onPressed: () async {
                Navigator.of(sheetContext).pop();
                await authVm.signOut();
              },
            ),
          ],
        ),
      ),
    ),
  );
}
