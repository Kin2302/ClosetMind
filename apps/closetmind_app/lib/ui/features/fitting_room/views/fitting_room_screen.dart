import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../../../data/services/closet_api_client.dart';
import '../../../../data/services/server_config_store.dart';
import '../../../../data/services/try_on_service.dart';
import '../../../../domain/models/fitting_room_models.dart';
import '../../../core/theme/atelier_motion.dart';
import '../../../core/theme/closet_colors.dart';
import '../../../core/theme/closet_typography.dart';
import '../../../core/widgets/server_config_sheet.dart';
import '../../../core/widgets/tactile_button.dart';
import '../../try_on/view_models/try_on_view_model.dart';
import '../../try_on/views/try_on_screen.dart';
import '../view_models/fitting_room_view_model.dart';
import '../widgets/moodboard_canvas.dart';
import '../widgets/room_comments_sheet.dart';
import '../widgets/room_garment_dock.dart';
import '../widgets/room_invite_sheet.dart';
import '../widgets/room_qr_scanner_sheet.dart';

class FittingRoomScreen extends StatefulWidget {
  const FittingRoomScreen({super.key, this.qrScannerOverride});

  final Future<String?> Function(BuildContext context)? qrScannerOverride;

  @override
  State<FittingRoomScreen> createState() => _FittingRoomScreenState();
}

class _FittingRoomScreenState extends State<FittingRoomScreen> {
  final _titleController = TextEditingController();
  final _codeController = TextEditingController();
  bool _allowGuestContribute = true;
  bool _requestedLobbyLoad = false;
  bool _isDockOpen = false;
  bool _joiningPendingInvite = false;
  bool _openingPendingInvite = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final vm = context.read<FittingRoomViewModel>();
      if (!_requestedLobbyLoad) {
        _requestedLobbyLoad = true;
        vm.loadHostedRooms();
      }
      _tryJoinPendingInvite(vm);
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final vm = context.read<FittingRoomViewModel>();
    if (vm.pendingInviteCode != null && !_joiningPendingInvite) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _tryJoinPendingInvite(context.read<FittingRoomViewModel>());
      });
    }
  }

  Future<void> _tryJoinPendingInvite(FittingRoomViewModel vm) async {
    if (_joiningPendingInvite || vm.isBusy || vm.currentUser == null) return;
    final code = vm.consumePendingInviteCode();
    if (code == null) return;
    _joiningPendingInvite = true;
    _codeController.text = code;
    try {
      await vm.joinRoomByInput(code);
    } finally {
      _joiningPendingInvite = false;
    }
  }

  Future<void> _scanQrCode(FittingRoomViewModel vm) async {
    final scanner = widget.qrScannerOverride ?? showRoomQrScannerSheet;
    final code = await scanner(context);
    if (!mounted || code == null || code.trim().isEmpty) return;
    _codeController.text = code;
    await vm.joinRoomByInput(code);
  }

  @override
  void dispose() {
    _titleController.dispose();
    _codeController.dispose();
    super.dispose();
  }

  Future<void> _pasteCode() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final raw = data?.text ?? '';
    if (!mounted || raw.trim().isEmpty) return;
    final extracted = FittingRoomCode.extract(raw);
    _codeController.text = extracted ?? raw.trim();
  }

  Future<void> _copyRoomCode(String code) async {
    await Clipboard.setData(ClipboardData(text: code));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text('Đã sao chép mã phòng $code.')));
  }

  void _openInviteSheet(FittingRoom room) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: context.closetColors.canvas,
      builder: (_) => RoomInviteSheet(
        roomCode: room.roomCode,
        roomTitle: room.title,
      ),
    );
  }

  void _openCommentsSheet(RoomOutfitLook look) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: context.closetColors.canvas,
      builder: (_) => RoomCommentsSheet(
        initialLookId: look.id,
        initialLookTitle: look.title,
      ),
    );
  }

  void _openFullscreenTryOn(
    FittingRoomViewModel vm,
    FittingRoom room,
    RoomOutfitLook look,
  ) {
    final hasSupported = look.items.any(
      (e) => TryOnService.mapGarmentCategory(e.category) != null,
    );
    if (!hasSupported) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              'Hãy thêm ít nhất 1 món đồ hợp lệ vào ${look.title} trước khi mặc thử.',
            ),
          ),
        );
      return;
    }

    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ChangeNotifierProvider<TryOnViewModel>(
          create: (_) => vm.createRoomTryOnViewModel(look),
          child: TryOnScreen(
            roomLaunch: RoomTryOnLaunchConfig(
              roomTitle: room.title,
              lookId: look.id,
              lookTitle: look.title,
              isHost: vm.isHost,
              onProjectToRoom: ({
                required garments,
                required personMode,
                required selectedModel,
                required beforeBytes,
                required resultBytes,
                required shareConsentConfirmed,
              }) =>
                  vm.publishTryOnResultToLook(
                    lookId: look.id,
                    garments: garments,
                    personMode: personMode,
                    selectedModel: selectedModel,
                    beforeBytes: beforeBytes,
                    resultBytes: resultBytes,
                    shareConsentConfirmed: shareConsentConfirmed,
                  ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _confirmCloseRoom(
    FittingRoomViewModel vm,
    FittingRoom room,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: Text('Đóng phòng #${room.roomCode}?'),
        content: const Text(
          'Phòng sẽ đóng vĩnh viễn, ảnh thử đồ AI tạm sẽ được dọn sạch và mọi người trong phòng sẽ quay về sảnh chờ.',
        ),
        actions: [
          TextButton(
            key: const Key('cancel_close_room_dialog_button'),
            onPressed: () => Navigator.of(dialogCtx).pop(false),
            child: const Text('Hủy'),
          ),
          TextButton(
            key: const Key('confirm_close_room_dialog_button'),
            onPressed: () => Navigator.of(dialogCtx).pop(true),
            child: Text(
              'Xác nhận đóng',
              style: TextStyle(color: context.closetColors.crimson),
            ),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await vm.closeRoom(room);
    }
  }

  void _openRoomSettingsSheet(FittingRoomViewModel vm, FittingRoom room) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: context.closetColors.canvas,
      builder: (sheetCtx) {
        final colors = sheetCtx.closetColors;
        final textTheme = Theme.of(sheetCtx).textTheme;
        return ChangeNotifierProvider<FittingRoomViewModel>.value(
          value: vm,
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
              child: Consumer<FittingRoomViewModel>(
                builder: (ctx, model, _) {
                  final liveRoom = model.activeRoom ?? room;
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text('Cài đặt phòng', style: textTheme.headlineMedium),
                      const SizedBox(height: 12),
                      Material(
                        color: colors.softStone,
                        borderRadius: BorderRadius.circular(14),
                        clipBehavior: Clip.antiAlias,
                        child: SwitchListTile(
                          key: const Key('room_settings_guest_contribute_switch'),
                          value: liveRoom.allowGuestContribute,
                          onChanged: liveRoom.isOpen
                              ? (val) => model.toggleGuestContribute(val)
                              : null,
                          title: Text(
                            'Cho bạn bè góp món từ tủ của họ',
                            style: textTheme.titleSmall,
                          ),
                          subtitle: Text(
                            'Khi tắt, khách vẫn phối đồ từ kệ phòng và bình chọn bình thường.',
                            style: textTheme.bodySmall,
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      TactileButton(
                        key: const Key('close_room_button'),
                        label: 'Đóng phòng & thoát ra sảnh',
                        icon: const Icon(Icons.lock_outline_rounded),
                        variant: ClosetButtonVariant.destructive,
                        expanded: true,
                        onPressed: () async {
                          Navigator.of(sheetCtx).pop();
                          await _confirmCloseRoom(vm, liveRoom);
                        },
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<FittingRoomViewModel>();
    final room = vm.activeRoom;

    if (room != null && vm.pendingOpenInviteSheet && !_openingPendingInvite) {
      if (vm.consumePendingOpenInviteSheet()) {
        _openingPendingInvite = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) {
            _openingPendingInvite = false;
            return;
          }
          _openInviteSheet(room);
          _openingPendingInvite = false;
        });
      }
    }

    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    return Scaffold(
      backgroundColor: context.closetColors.runway,
      body: SafeArea(
        bottom: false,
        child: AnimatedSwitcher(
          duration: disableAnimations
              ? Duration.zero
              : AtelierMotion.standard,
          switchInCurve: AtelierMotion.easeOut,
          switchOutCurve: AtelierMotion.easeIn,
          transitionBuilder: (child, animation) {
            if (disableAnimations) return child;
            return FadeTransition(
              opacity: animation,
              child: ScaleTransition(
                scale: Tween<double>(begin: 0.97, end: 1.0).animate(animation),
                child: child,
              ),
            );
          },
          child: KeyedSubtree(
            key: ValueKey(room?.roomCode ?? 'lobby'),
            child: room == null
                ? _buildLobby(context, vm)
                : _buildRoomSpace(context, vm, room),
          ),
        ),
      ),
    );
  }

  Widget _buildLobby(BuildContext context, FittingRoomViewModel vm) {
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 120),
      children: [
        Semantics(
          header: true,
          child: Text('Phòng thay đồ chung', style: textTheme.headlineLarge),
        ),
        const SizedBox(height: 4),
        Text(
          'Ghép bộ realtime 2 lớp: bình chọn cùng bạn bè (0 tốn AI) rồi mặc thử AI chung có cache.',
          style: textTheme.bodyMedium?.copyWith(color: colors.warmUmber),
        ),
        if (vm.noticeMessage != null) ...[
          const SizedBox(height: 14),
          _NoticeBanner(
            message: vm.noticeMessage!,
            onDismiss: vm.clearNotice,
          ),
        ],
        if (vm.errorMessage != null) ...[
          const SizedBox(height: 14),
          _ErrorBanner(
            message: vm.errorMessage!,
            onDismiss: vm.clearError,
          ),
        ],
        const SizedBox(height: 18),
        _FramedSection(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                header: true,
                child: Text('Tạo phòng mới', style: textTheme.headlineSmall),
              ),
              const SizedBox(height: 4),
              Text(
                'Tủ đồ riêng của bạn luôn được giữ kín; chỉ món bạn chạm đưa lên mới chia sẻ vào phòng.',
                style: textTheme.bodySmall,
              ),
              const SizedBox(height: 12),
              TextField(
                key: const Key('create_room_title_field'),
                controller: _titleController,
                maxLength: 80,
                decoration: const InputDecoration(
                  labelText: 'Tên phòng',
                  hintText: 'Phối đồ cuối tuần',
                  counterText: '',
                ),
              ),
              const SizedBox(height: 8),
              Material(
                color: colors.softStone,
                borderRadius: BorderRadius.circular(14),
                clipBehavior: Clip.antiAlias,
                child: SwitchListTile(
                  key: const Key('allow_guest_contribute_switch'),
                  value: _allowGuestContribute,
                  onChanged: (v) => setState(() => _allowGuestContribute = v),
                  title: Text(
                    'Cho bạn bè góp món từ tủ của họ',
                    style: textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              TactileButton(
                key: const Key('create_room_button'),
                label: 'Tạo phòng ngay',
                icon: const Icon(Icons.add_circle_outline_rounded),
                expanded: true,
                isLoading: vm.isBusy,
                onPressed: vm.isBusy
                    ? null
                    : () => vm.createRoom(
                          title: _titleController.text,
                          allowGuestContribute: _allowGuestContribute,
                        ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        _FramedSection(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                header: true,
                child: Text(
                  'Tham gia bằng mã 6 ký tự',
                  style: textTheme.headlineSmall,
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      key: const Key('join_room_code_field'),
                      controller: _codeController,
                      textCapitalization: TextCapitalization.characters,
                      decoration: const InputDecoration(
                        labelText: 'Mã phòng hoặc link mời',
                        hintText: 'VD: CM84K2 hoặc dán link mời',
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Semantics(
                    button: true,
                    excludeSemantics: true,
                    label: 'Dán mã phòng từ bộ nhớ tạm',
                    child: Tooltip(
                      message: 'Dán mã phòng từ bộ nhớ tạm',
                      child: SizedBox(
                        width: 48,
                        height: 48,
                        child: Material(
                          color: colors.softStone,
                          borderRadius: BorderRadius.circular(14),
                          child: InkWell(
                            key: const Key('paste_room_code_button'),
                            borderRadius: BorderRadius.circular(14),
                            onTap: _pasteCode,
                            child: Icon(
                              Icons.content_paste_rounded,
                              color: colors.charcoalInk,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Semantics(
                    button: true,
                    excludeSemantics: true,
                    label: 'Quét mã QR mời vào phòng',
                    child: Tooltip(
                      message: 'Quét mã QR',
                      child: SizedBox(
                        width: 48,
                        height: 48,
                        child: Material(
                          color: colors.softStone,
                          borderRadius: BorderRadius.circular(14),
                          child: InkWell(
                            key: const Key('scan_room_qr_button'),
                            borderRadius: BorderRadius.circular(14),
                            onTap: vm.isBusy ? null : () => _scanQrCode(vm),
                            child: Icon(
                              Icons.qr_code_scanner_rounded,
                              color: colors.charcoalInk,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TactileButton(
                key: const Key('join_room_button'),
                label: 'Vào phòng',
                icon: const Icon(Icons.login_rounded),
                variant: ClosetButtonVariant.secondary,
                expanded: true,
                isLoading: vm.isBusy,
                onPressed: vm.isBusy
                    ? null
                    : () => vm.joinRoomByInput(_codeController.text),
              ),
            ],
          ),
        ),
        if (vm.hostedRooms.isNotEmpty) ...[
          const SizedBox(height: 20),
          Semantics(
            header: true,
            child: Text('Phòng bạn đang mở', style: textTheme.headlineSmall),
          ),
          const SizedBox(height: 10),
          for (final hosted in vm.hostedRooms) ...[
            _HostedRoomCard(
              room: hosted,
              onRejoin: () => vm.joinRoomByInput(hosted.roomCode),
              onClose: () => _confirmCloseRoom(vm, hosted),
            ),
            const SizedBox(height: 10),
          ],
        ],
      ],
    );
  }

  Widget _buildRoomSpace(
    BuildContext context,
    FittingRoomViewModel vm,
    FittingRoom room,
  ) {
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;
    final activeLook = vm.activeLook;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
          child: _RoomTopBar(
            room: room,
            members: vm.members,
            isHost: vm.isHost,
            onLeave: vm.leaveActiveRoom,
            onCopyCode: () => _copyRoomCode(room.roomCode),
            onOpenInvite: () => _openInviteSheet(room),
            onOpenSettings:
                vm.isHost ? () => _openRoomSettingsSheet(vm, room) : null,
          ),
        ),
        if (!room.isOpen)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Semantics(
              container: true,
              liveRegion: true,
              child: Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: colors.crimsonContainer,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  'Phòng thay đồ này đã được chủ phòng đóng (chế độ chỉ xem).',
                  style: textTheme.bodySmall?.copyWith(color: colors.crimson),
                ),
              ),
            ),
          ),
        if (vm.errorMessage != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: _ErrorBanner(
              message: vm.errorMessage!,
              onDismiss: vm.clearError,
            ),
          ),
        Expanded(
          child: Stack(
            children: [
              MoodboardCanvas(
                vm: vm,
                isDockOpen: _isDockOpen,
                onToggleDock: () => setState(() => _isDockOpen = !_isDockOpen),
                onOpenInvite: () => _openInviteSheet(room),
                onOpenComments: _openCommentsSheet,
                onOpenTryOn: (look) => _openFullscreenTryOn(vm, room, look),
              ),
              if (_isDockOpen)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: RoomGarmentDock(
                    localItems: vm.localItems,
                    rackItems: vm.rackItems,
                    canContributeFromOwnCloset: vm.canContributeFromOwnCloset,
                    isRoomOpen: room.isOpen,
                    activeLookTitle: activeLook?.title ?? 'Bộ #1',
                    onTapOwnItem: vm.toggleOwnGarmentOnBoard,
                    onTapRackItem: vm.toggleRackItemOnBoard,
                    onClose: () => setState(() => _isDockOpen = false),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _RoomTopBar extends StatelessWidget {
  const _RoomTopBar({
    required this.room,
    required this.members,
    required this.isHost,
    required this.onLeave,
    required this.onCopyCode,
    required this.onOpenInvite,
    this.onOpenSettings,
  });

  final FittingRoom room;
  final List<RoomMember> members;
  final bool isHost;
  final VoidCallback onLeave;
  final VoidCallback onCopyCode;
  final VoidCallback onOpenInvite;
  final VoidCallback? onOpenSettings;

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;
    final visibleMembers = members.take(4).toList(growable: false);
    final memberNames = members.map((e) => e.displayName).join(', ');

    return Row(
      children: [
        IconButton(
          key: const Key('leave_room_button'),
          tooltip: 'Rời phòng',
          onPressed: onLeave,
          icon: const Icon(Icons.arrow_back_rounded),
        ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                room.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: textTheme.headlineSmall,
              ),
              const SizedBox(height: 2),
              Semantics(
                button: true,
                label: 'Sao chép mã phòng ${room.roomCode}',
                child: Material(
                  type: MaterialType.transparency,
                  child: InkWell(
                    key: const Key('room_code_pill'),
                    onTap: onCopyCode,
                    borderRadius: BorderRadius.circular(999),
                    child: ExcludeSemantics(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(
                          minHeight: 48,
                          minWidth: 48,
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 8,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                '#${room.roomCode}',
                                style: ClosetTypography.tabular(
                                  textTheme.labelMedium?.copyWith(
                                    color: colors.deepTerracottaInk,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 4),
                              Icon(
                                Icons.copy_rounded,
                                size: 13,
                                color: colors.deepTerracottaInk,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        if (visibleMembers.isNotEmpty) ...[
          Semantics(
            label: 'Thành viên trong phòng: $memberNames',
            excludeSemantics: true,
            child: SizedBox(
              width: 28 + (visibleMembers.length - 1) * 18,
              height: 28,
              child: Stack(
                children: [
                  for (var i = 0; i < visibleMembers.length; i++)
                    Positioned(
                      left: i * 18.0,
                      child: Container(
                        width: 28,
                        height: 28,
                        decoration: BoxDecoration(
                          color: visibleMembers[i].isHost
                              ? colors.espressoBlack
                              : colors.terracottaWash,
                          shape: BoxShape.circle,
                          border: Border.all(color: colors.runway, width: 2),
                        ),
                        alignment: Alignment.center,
                        child: Padding(
                          padding: const EdgeInsets.all(2),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              visibleMembers[i].displayName.characters.first
                                  .toUpperCase(),
                              style: textTheme.labelSmall?.copyWith(
                                color: visibleMembers[i].isHost
                                    ? colors.canvas
                                    : colors.deepTerracottaInk,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 4),
        ],
        if (isHost && onOpenSettings != null)
          IconButton(
            key: const Key('open_room_settings_button'),
            tooltip: 'Cài đặt phòng',
            onPressed: onOpenSettings,
            icon: const Icon(Icons.tune_rounded),
          ),
      ],
    );
  }
}

class _HostedRoomCard extends StatelessWidget {
  const _HostedRoomCard({
    required this.room,
    required this.onRejoin,
    required this.onClose,
  });

  final FittingRoom room;
  final VoidCallback onRejoin;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;

    return _FramedSection(
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  room.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.titleMedium,
                ),
                const SizedBox(height: 4),
                Text(
                  room.lobbySummaryLabel,
                  style: ClosetTypography.tabular(
                    textTheme.bodySmall?.copyWith(color: colors.warmUmber),
                  ),
                ),
              ],
            ),
          ),
          Semantics(
            button: true,
            excludeSemantics: true,
            label: 'Đóng phòng ${room.title}',
            child: TextButton(
              key: Key('lobby_close_room_${room.roomCode}'),
              style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
              onPressed: onClose,
              child: const Text('Đóng'),
            ),
          ),
          const SizedBox(width: 4),
          TactileButton(label: 'Vào lại', onPressed: onRejoin),
        ],
      ),
    );
  }
}

class _FramedSection extends StatelessWidget {
  const _FramedSection({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.canvas,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colors.hairlineSand),
      ),
      child: child,
    );
  }
}

class _NoticeBanner extends StatelessWidget {
  const _NoticeBanner({required this.message, required this.onDismiss});

  final String message;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    return Container(
      key: const Key('fitting_room_notice_banner'),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: colors.sageMist,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colors.deepSage.withValues(alpha: 0.25)),
      ),
      child: Row(
        children: [
          Icon(Icons.info_outline_rounded, size: 18, color: colors.deepSage),
          const SizedBox(width: 8),
          Expanded(
            child: Semantics(
              liveRegion: true,
              child: Text(
                message,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: colors.deepSage,
                ),
              ),
            ),
          ),
          IconButton(
            tooltip: 'Đóng thông báo',
            onPressed: onDismiss,
            icon: Icon(Icons.close_rounded, size: 18, color: colors.deepSage),
          ),
        ],
      ),
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.message, required this.onDismiss});

  final String message;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: colors.crimsonContainer,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              liveRegion: true,
              child: Text(
                message,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: colors.crimson,
                ),
              ),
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
    );
  }
}
