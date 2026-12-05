import 'package:flutter/material.dart';

import '../../../core/theme/closet_colors.dart';
import '../../../core/widgets/tactile_button.dart';

/// Opens a compact 1-tap privacy consent Bottom Sheet before sending a
/// personal photo temporarily to the Virtual Try-On server.
Future<bool> showTryOnConsentSheet(BuildContext context) async {
  final result = await showModalBottomSheet<bool>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: context.closetColors.canvas,
    builder: (_) => const _TryOnConsentSheet(),
  );
  return result ?? false;
}

class _TryOnConsentSheet extends StatefulWidget {
  const _TryOnConsentSheet();

  @override
  State<_TryOnConsentSheet> createState() => _TryOnConsentSheetState();
}

class _TryOnConsentSheetState extends State<_TryOnConsentSheet> {
  bool _checked = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: colors.terracottaWash,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.lock_outline_rounded,
                    size: 20,
                    color: colors.deepTerracottaInk,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(
                      'Xác nhận ảnh cá nhân',
                      style: textTheme.headlineMedium,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              'Ảnh gốc chỉ lưu trên máy bạn, chỉ gửi tạm lên máy chủ AI để xử lý và không lưu trữ.',
              style: textTheme.bodyMedium?.copyWith(color: colors.warmUmber),
            ),
            const SizedBox(height: 12),
            Material(
              color: colors.softStone,
              borderRadius: BorderRadius.circular(14),
              clipBehavior: Clip.antiAlias,
              child: CheckboxListTile(
                key: const Key('tryon_consent_checkbox'),
                value: _checked,
                onChanged: (value) => setState(() => _checked = value ?? false),
                controlAffinity: ListTileControlAffinity.leading,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 2,
                ),
                title: Text(
                  'Tôi đồng ý gửi tạm ảnh này để thử đồ AI',
                  style: textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: colors.charcoalInk,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 16),
            TactileButton(
              key: const Key('tryon_consent_confirm_button'),
              label: 'Đồng ý & Thử ngay',
              icon: const Icon(Icons.auto_awesome_outlined),
              variant: ClosetButtonVariant.aiAccent,
              expanded: true,
              onPressed: _checked
                  ? () => Navigator.of(context).pop(true)
                  : null,
            ),
          ],
        ),
      ),
    );
  }
}
