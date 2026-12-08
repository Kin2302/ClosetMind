import 'package:flutter/material.dart';

import '../../../../data/services/closet_api_client.dart';
import '../../../../data/services/garment_photo_picker.dart';
import '../../../../data/services/server_config_store.dart';
import '../../../core/theme/closet_colors.dart';
import '../../../core/widgets/server_config_sheet.dart';
import '../../../core/widgets/tactile_button.dart';
import '../view_models/garment_editor_view_model.dart';
import 'garment_editor_form_widgets.dart';

class GarmentPhotoStudioCard extends StatelessWidget {
  const GarmentPhotoStudioCard({super.key, required this.vm});

  final GarmentEditorViewModel vm;

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colors.canvas,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: colors.hairlineSand),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AspectRatio(
            aspectRatio: 4 / 3,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ColoredBox(
                    color: colors.softStone,
                    child: _buildPreview(context),
                  ),
                  if (vm.isSegmenting || vm.isRecognizing)
                    Semantics(
                      container: true,
                      liveRegion: true,
                      child: Container(
                        color: colors.espressoBlack.withValues(alpha: 0.62),
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            ExcludeSemantics(
                              child: CircularProgressIndicator(
                                color: colors.canvas,
                                strokeWidth: 2.5,
                              ),
                            ),
                            const SizedBox(height: 14),
                            Text(
                              vm.isSegmenting
                                  ? 'Đang tách nền trên máy (ML Kit)...'
                                  : 'AI đang nhận diện món đồ...',
                              style: textTheme.labelLarge?.copyWith(
                                color: colors.canvas,
                              ),
                              textAlign: TextAlign.center,
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TactileButton(
                  key: const Key('editor_pick_camera_button'),
                  label: 'Chụp ảnh',
                  icon: const Icon(Icons.photo_camera_outlined),
                  variant: ClosetButtonVariant.secondary,
                  expanded: true,
                  onPressed: vm.isBusy
                      ? null
                      : () => vm.pickPhoto(PhotoSource.camera),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TactileButton(
                  key: const Key('editor_pick_gallery_button'),
                  label: 'Thư viện',
                  icon: const Icon(Icons.photo_library_outlined),
                  variant: ClosetButtonVariant.secondary,
                  expanded: true,
                  onPressed: vm.isBusy
                      ? null
                      : () => vm.pickPhoto(PhotoSource.gallery),
                ),
              ),
            ],
          ),
          if (vm.hasLocalPhoto) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (vm.hasCutout) ...[
                  GarmentSelectChip(
                    key: const Key('editor_toggle_cutout'),
                    label: 'Đã tách nền',
                    selected: vm.useCutout,
                    onTap: vm.isBusy ? null : () => vm.setUseCutout(true),
                  ),
                  GarmentSelectChip(
                    key: const Key('editor_toggle_original'),
                    label: 'Ảnh gốc',
                    selected: !vm.useCutout,
                    onTap: vm.isBusy ? null : () => vm.setUseCutout(false),
                  ),
                ],
                TactileButton(
                  key: const Key('editor_rescan_ai_button'),
                  label: 'Quét lại AI',
                  icon: const Icon(Icons.auto_awesome_outlined),
                  variant: ClosetButtonVariant.aiAccent,
                  onPressed: vm.isBusy ? null : vm.rescanWithAi,
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildPreview(BuildContext context) {
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;
    final bytes = vm.activeImageBytes;
    if (bytes != null) {
      return Image.memory(
        bytes,
        fit: BoxFit.contain,
        semanticLabel: vm.useCutout
            ? 'Ảnh món đồ đã tách nền'
            : 'Ảnh gốc món đồ',
        errorBuilder: (_, _, _) => _emptyPlaceholder(colors, textTheme),
      );
    }
    final url = vm.existingImageUrl;
    if (url != null && url.isNotEmpty) {
      return Image.network(
        url,
        fit: BoxFit.contain,
        semanticLabel: 'Ảnh hiện tại của món đồ',
        errorBuilder: (_, _, _) => _emptyPlaceholder(colors, textTheme),
      );
    }
    return _emptyPlaceholder(colors, textTheme);
  }

  Widget _emptyPlaceholder(ClosetColors colors, TextTheme textTheme) {
    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.add_a_photo_outlined,
            size: 36,
            color: colors.warmUmber,
          ),
          const SizedBox(height: 10),
          Text(
            'Chụp hoặc chọn ảnh 1 món đồ',
            style: textTheme.titleSmall,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 4),
          Text(
            'Tách nền tự động ngay trên máy và AI điền sẵn thông tin để bạn rà soát.',
            style: textTheme.bodySmall?.copyWith(color: colors.warmUmber),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}

class GarmentEditorNoticeBanner extends StatelessWidget {
  const GarmentEditorNoticeBanner({super.key, required this.notice});

  final EditorNotice notice;

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;

    final (Color bg, Color fg, IconData icon) = switch (notice.tone) {
      EditorNoticeTone.success => (
        colors.deepSage.withValues(alpha: 0.12),
        colors.deepSage,
        Icons.auto_awesome_rounded,
      ),
      EditorNoticeTone.info => (
        colors.softStone,
        colors.charcoalInk,
        Icons.info_outline_rounded,
      ),
      EditorNoticeTone.warning => (
        colors.terracottaWash,
        colors.deepTerracottaInk,
        Icons.tips_and_updates_outlined,
      ),
    };

    return Semantics(
      container: true,
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 18, color: fg),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                notice.message,
                style: textTheme.bodySmall?.copyWith(color: fg),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class GarmentEditorErrorBanner extends StatelessWidget {
  const GarmentEditorErrorBanner({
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
