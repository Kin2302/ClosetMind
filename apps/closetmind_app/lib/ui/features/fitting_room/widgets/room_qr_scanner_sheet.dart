import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../../../domain/models/fitting_room_models.dart';
import '../../../core/theme/closet_colors.dart';
import '../../../core/widgets/tactile_button.dart';

/// Opens a modal camera sheet to scan a ClosetMind Fitting Room QR code
/// and returns the extracted 6-character room code (or `null` if cancelled).
Future<String?> showRoomQrScannerSheet(BuildContext context) {
  return showModalBottomSheet<String>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    backgroundColor: Colors.black,
    builder: (_) => const _RoomQrScannerSheet(),
  );
}

class _RoomQrScannerSheet extends StatefulWidget {
  const _RoomQrScannerSheet();

  @override
  State<_RoomQrScannerSheet> createState() => _RoomQrScannerSheetState();
}

class _RoomQrScannerSheetState extends State<_RoomQrScannerSheet> {
  final MobileScannerController _controller = MobileScannerController(
    formats: const [BarcodeFormat.qrCode],
    detectionSpeed: DetectionSpeed.normal,
  );

  bool _handled = false;
  bool _torchOn = false;
  String? _invalidNotice;
  DateTime? _lastInvalidAt;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onDetect(BarcodeCapture capture) {
    if (_handled) return;
    for (final barcode in capture.barcodes) {
      final raw = barcode.rawValue;
      if (raw == null || raw.trim().isEmpty) continue;
      final code = FittingRoomCode.extract(raw);
      if (code != null) {
        _handled = true;
        if (mounted) {
          Navigator.of(context).pop(code);
        }
        return;
      }
    }

    final now = DateTime.now();
    if (_lastInvalidAt == null ||
        now.difference(_lastInvalidAt!) > const Duration(seconds: 2)) {
      _lastInvalidAt = now;
      if (mounted) {
        setState(() {
          _invalidNotice =
              'Mã QR này không phải lời mời Phòng thử đồ ClosetMind.';
        });
      }
    }
  }

  Future<void> _toggleTorch() async {
    try {
      await _controller.toggleTorch();
      if (mounted) {
        setState(() => _torchOn = !_torchOn);
      }
    } catch (_) {
      // Ignore torch failures on devices without flash.
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;
    final height = MediaQuery.sizeOf(context).height * 0.86;

    return SizedBox(
      height: height,
      child: Stack(
        fit: StackFit.expand,
        children: [
          MobileScanner(
            controller: _controller,
            onDetect: _onDetect,
            errorBuilder: (context, error) {
              return Container(
                color: colors.runway,
                padding: const EdgeInsets.all(24),
                child: SafeArea(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.no_photography_outlined,
                        size: 52,
                        color: colors.warmUmber,
                      ),
                      const SizedBox(height: 16),
                      Text(
                        'Chưa mở được camera để quét mã',
                        textAlign: TextAlign.center,
                        style: textTheme.headlineSmall,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Hãy cấp quyền Camera cho ClosetMind trong Cài đặt máy, hoặc quay lại để nhập/dán mã phòng 6 ký tự.',
                        textAlign: TextAlign.center,
                        style: textTheme.bodyMedium?.copyWith(
                          color: colors.warmUmber,
                        ),
                      ),
                      const SizedBox(height: 24),
                      TactileButton(
                        key: const Key('qr_manual_fallback_button'),
                        label: 'Nhập mã thủ công',
                        icon: const Icon(Icons.keyboard_outlined),
                        expanded: true,
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
          // Atelier framing overlay
          IgnorePointer(
            child: Center(
              child: Container(
                width: 240,
                height: 240,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: colors.terracotta, width: 3),
                ),
              ),
            ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      _OverlayCircleButton(
                        key: const Key('qr_close_button'),
                        tooltip: 'Đóng máy quét',
                        icon: Icons.close_rounded,
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                      _OverlayCircleButton(
                        key: const Key('qr_torch_button'),
                        tooltip: _torchOn ? 'Tắt đèn' : 'Bật đèn',
                        icon: _torchOn
                            ? Icons.flash_on_rounded
                            : Icons.flash_off_rounded,
                        onPressed: _toggleTorch,
                      ),
                    ],
                  ),
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (_invalidNotice != null)
                        Container(
                          margin: const EdgeInsets.only(bottom: 10),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: colors.crimsonContainer,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Text(
                            _invalidNotice!,
                            textAlign: TextAlign.center,
                            style: textTheme.bodySmall?.copyWith(
                              color: colors.crimson,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: colors.espressoBlack.withValues(alpha: 0.85),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          'Đưa mã QR phòng ClosetMind vào giữa khung',
                          textAlign: TextAlign.center,
                          style: textTheme.bodySmall?.copyWith(
                            color: colors.runway,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _OverlayCircleButton extends StatelessWidget {
  const _OverlayCircleButton({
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
        child: Material(
          color: colors.espressoBlack.withValues(alpha: 0.78),
          shape: const CircleBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onPressed,
            child: SizedBox(
              width: 48,
              height: 48,
              child: Icon(icon, color: colors.runway),
            ),
          ),
        ),
      ),
    );
  }
}
