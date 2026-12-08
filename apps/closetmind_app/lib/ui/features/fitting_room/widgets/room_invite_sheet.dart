import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../../../domain/models/fitting_room_models.dart';
import '../../../core/theme/closet_colors.dart';
import '../../../core/theme/closet_typography.dart';
import '../../../core/widgets/tactile_button.dart';

class RoomInviteSheet extends StatelessWidget {
  const RoomInviteSheet({
    super.key,
    required this.roomCode,
    required this.roomTitle,
  });

  final String roomCode;
  final String roomTitle;

  Future<void> _copyText(BuildContext context, String text, String message) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;
    final inviteUri = FittingRoomCode.inviteUri(roomCode);
    final shareText = FittingRoomCode.inviteShareText(roomCode, roomTitle);

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: colors.hairlineSand,
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text('Mời bạn vào phòng', style: textTheme.headlineMedium),
              const SizedBox(height: 6),
              Text(
                'Bạn bè có thể quét mã QR, mở link trên Web hoặc dán vào App để cùng ghép đồ và bình chọn realtime.',
                style: textTheme.bodyMedium?.copyWith(color: colors.warmUmber),
              ),
              const SizedBox(height: 20),
              Center(
                child: Semantics(
                  label: 'Mã QR mời vào phòng $roomCode',
                  excludeSemantics: true,
                  child: Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: colors.canvas,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: colors.hairlineSand),
                    ),
                    child: QrImageView(
                      data: inviteUri,
                      version: QrVersions.auto,
                      size: 184,
                      backgroundColor: colors.canvas,
                      eyeStyle: QrEyeStyle(
                        eyeShape: QrEyeShape.square,
                        color: colors.espressoBlack,
                      ),
                      dataModuleStyle: QrDataModuleStyle(
                        dataModuleShape: QrDataModuleShape.square,
                        color: colors.espressoBlack,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                  decoration: BoxDecoration(
                    color: colors.softStone,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: colors.hairlineSand),
                  ),
                  child: Text(
                    roomCode,
                    style: ClosetTypography.tabular(
                      textTheme.headlineMedium?.copyWith(
                        letterSpacing: 4,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 20),
              Row(
                children: [
                  Expanded(
                    child: TactileButton(
                      key: const Key('copy_room_code_button'),
                      label: 'Sao chép mã',
                      icon: const Icon(Icons.copy_rounded),
                      variant: ClosetButtonVariant.secondary,
                      expanded: true,
                      onPressed: () => _copyText(
                        context,
                        roomCode,
                        'Đã sao chép mã phòng $roomCode.',
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TactileButton(
                      key: const Key('copy_room_invite_button'),
                      label: 'Sao chép lời mời',
                      icon: const Icon(Icons.share_outlined),
                      variant: ClosetButtonVariant.primary,
                      expanded: true,
                      onPressed: () => _copyText(
                        context,
                        shareText,
                        'Đã sao chép lời mời kèm link phòng.',
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
