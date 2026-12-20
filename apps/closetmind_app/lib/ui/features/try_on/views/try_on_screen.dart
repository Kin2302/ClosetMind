import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../../data/services/closet_api_client.dart';
import '../../../../data/services/garment_photo_picker.dart';
import '../../../../data/services/server_config_store.dart';
import '../../../../data/services/try_on_service.dart';
import '../../../../domain/models/garment_item.dart';
import '../../../../domain/models/wardrobe_catalog.dart';
import '../../../core/theme/closet_colors.dart';
import '../../../core/widgets/server_config_sheet.dart';
import '../../../core/widgets/tactile_button.dart';
import '../../closet/widgets/atelier_cabinet_catalog.dart';
import '../../closet/widgets/garment_card.dart';
import '../view_models/try_on_view_model.dart';
import '../widgets/quick_snap_garment_sheet.dart';
import '../widgets/try_on_consent_sheet.dart';
import '../widgets/try_on_stage_card.dart';

class RoomTryOnLaunchConfig {
  const RoomTryOnLaunchConfig({
    required this.roomTitle,
    required this.lookId,
    required this.lookTitle,
    required this.isHost,
    required this.onProjectToRoom,
  });

  final String roomTitle;
  final String lookId;
  final String lookTitle;
  final bool isHost;
  final Future<bool> Function({
    required List<GarmentItem> garments,
    required TryOnPersonMode personMode,
    required TryOnModelPreset selectedModel,
    required Uint8List beforeBytes,
    required Uint8List resultBytes,
    required bool shareConsentConfirmed,
  })
  onProjectToRoom;
}

class TryOnScreen extends StatefulWidget {
  const TryOnScreen({super.key, this.roomLaunch});

  final RoomTryOnLaunchConfig? roomLaunch;

  @override
  State<TryOnScreen> createState() => _TryOnScreenState();
}

class _TryOnScreenState extends State<TryOnScreen> {
  String _selectedCategory = WardrobeCatalog.allCategory;
  bool _projectShareConsent = false;
  bool _isProjecting = false;

  Future<void> _handleSaveResult(TryOnViewModel vm) async {
    final saved = await vm.saveCurrentResultToGallery();
    if (!mounted || !saved) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(
          content: Text('Đã lưu ảnh vào Thư viện ảnh (ClosetMind).'),
        ),
      );
  }

  Future<void> _handleRunTryOn(TryOnViewModel vm) async {
    if (vm.needsPersonalPhotoConsent) {
      final accepted = await showTryOnConsentSheet(context);
      if (!mounted || !accepted) return;
      vm.setPersonalPhotoConsent(true);
    }
    await vm.runTryOn();
  }

  Future<void> _handleQuickSnap(TryOnViewModel vm) async {
    final source = await _showQuickSnapSourceSheet();
    if (!mounted || source == null) return;
    final photo = await vm.pickQuickSnapPhoto(source);
    if (!mounted || photo == null) return;
    final snap = await showQuickSnapGarmentSheet(
      context,
      photo: photo,
      onRecognize: vm.recognizeQuickSnapPhoto,
    );
    if (!mounted || snap == null) return;
    vm.setQuickSnapGarment(snap);
    await _handleRunTryOn(vm);
  }

  Future<PhotoSource?> _showQuickSnapSourceSheet() {
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;
    return showModalBottomSheet<PhotoSource>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: colors.canvas,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (sheetContext) => SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              child: Text(
                'Chụp hoặc chọn ảnh đồ muốn ướm',
                style: textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(height: 10),
            ListTile(
              key: const Key('quick_snap_source_camera'),
              minTileHeight: 52,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
              leading: Icon(Icons.photo_camera_outlined, color: colors.terracotta),
              title: const Text('Chụp ảnh ngay'),
              subtitle: const Text('Chụp đồ treo trên kệ hoặc người mặc'),
              onTap: () => Navigator.of(sheetContext).pop(PhotoSource.camera),
            ),
            const SizedBox(height: 4),
            ListTile(
              key: const Key('quick_snap_source_gallery'),
              minTileHeight: 52,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
              leading: Icon(Icons.photo_library_outlined, color: colors.charcoalInk),
              title: const Text('Chọn ảnh có sẵn'),
              subtitle: const Text('Lấy ảnh vừa chụp từ thư viện máy'),
              onTap: () => Navigator.of(sheetContext).pop(PhotoSource.gallery),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<TryOnViewModel>();
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;
    final bottomPadding = MediaQuery.paddingOf(context).bottom;
    final textScale = MediaQuery.textScalerOf(context).scale(1);
    final supported = vm.supportedGarments;
    final selectedGarments = vm.selectedGarments;
    final quickSnap = vm.quickSnapGarment;
    final canQuickSnap = widget.roomLaunch == null;
    final selectedIds = selectedGarments.map((e) => e.id).toSet();
    final selectedCategories = selectedGarments.map((e) => e.category).toSet();
    final filtered = supported
        .where(
          (e) =>
              _selectedCategory == WardrobeCatalog.allCategory ||
              e.category == _selectedCategory,
        )
        .toList(growable: false);

    final bodyContent = SafeArea(
      bottom: false,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final useFixedViewport =
              widget.roomLaunch == null &&
              constraints.maxHeight >= (vm.sessionHistory.isEmpty ? 640 : 740) &&
              textScale <= 1.25 &&
              vm.errorMessage == null &&
              vm.lastPartialNotice == null &&
              supported.isNotEmpty;

          if (useFixedViewport) {
            return Padding(
              padding: EdgeInsets.fromLTRB(16, 8, 16, bottomPadding + 92),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _TopHeaderBar(
                    mode: vm.mode,
                    onSelectMode: vm.isRunning ? null : vm.setMode,
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: TryOnStageCard(
                      vm: vm,
                      onSaveResult: () => _handleSaveResult(vm),
                    ),
                  ),
                  if (quickSnap != null) ...[
                    const SizedBox(height: 6),
                    _QuickSnapSelectedBanner(
                      snap: quickSnap,
                      isRunning: vm.isRunning,
                      onClear: vm.clearQuickSnapGarment,
                    ),
                  ] else if (selectedGarments.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    _SelectedGarmentsStrip(
                      selectedGarments: selectedGarments,
                      isRunning: vm.isRunning,
                      onRemove: vm.toggleGarment,
                      onClearAll: vm.clearSelection,
                    ),
                  ],
                  const SizedBox(height: 6),
                  _GarmentPickerTray(
                    selectedCategory: _selectedCategory,
                    selectedCategories: selectedCategories,
                    filtered: filtered,
                    selectedIds: selectedIds,
                    isRunning: vm.isRunning,
                    onQuickSnap: canQuickSnap && !vm.isRunning
                        ? () => _handleQuickSnap(vm)
                        : null,
                    onSelectCategory: (cat) =>
                        setState(() => _selectedCategory = cat),
                    onToggleGarment: vm.toggleGarment,
                  ),
                  const SizedBox(height: 8),
                  _RunTryOnCta(
                    vm: vm,
                    onPressed: vm.canTriggerTryOn
                        ? () => _handleRunTryOn(vm)
                        : null,
                  ),
                ],
              ),
            );
          }

          final mirrorHeight = (constraints.maxHeight * 0.48).clamp(320.0, 420.0);
          return SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              16,
              10,
              16,
              bottomPadding + (widget.roomLaunch != null ? 32 : 112),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (widget.roomLaunch == null)
                  _TopHeaderBar(
                    mode: vm.mode,
                    onSelectMode: vm.isRunning ? null : vm.setMode,
                  )
                else
                  Align(
                    alignment: Alignment.center,
                    child: _CompactModeSwitcher(
                      mode: vm.mode,
                      onSelect: vm.isRunning ? null : vm.setMode,
                    ),
                  ),
                if (vm.errorMessage != null) ...[
                  const SizedBox(height: 10),
                  _ErrorBanner(
                    message: vm.errorMessage!,
                    onDismiss: vm.clearError,
                  ),
                ],
                const SizedBox(height: 10),
                SizedBox(
                  height: mirrorHeight,
                  child: TryOnStageCard(
                    vm: vm,
                    onSaveResult: () => _handleSaveResult(vm),
                  ),
                ),
                if (widget.roomLaunch != null && vm.hasResult) ...[
                  const SizedBox(height: 12),
                  _buildRoomProjectionCard(context, vm, widget.roomLaunch!),
                ],
                if (supported.isEmpty) ...[
                  const SizedBox(height: 14),
                  _EmptyTryOnWardrobeCard(
                    onAddGarment: () => context.push('/closet/add'),
                    onQuickSnap: canQuickSnap && !vm.isRunning
                        ? () => _handleQuickSnap(vm)
                        : null,
                  ),
                  if (quickSnap != null) ...[
                    const SizedBox(height: 10),
                    _QuickSnapSelectedBanner(
                      snap: quickSnap,
                      isRunning: vm.isRunning,
                      onClear: vm.clearQuickSnapGarment,
                    ),
                    const SizedBox(height: 12),
                    _RunTryOnCta(
                      vm: vm,
                      onPressed: vm.canTriggerTryOn
                          ? () => _handleRunTryOn(vm)
                          : null,
                    ),
                  ],
                ] else ...[
                  if (quickSnap != null) ...[
                    const SizedBox(height: 10),
                    _QuickSnapSelectedBanner(
                      snap: quickSnap,
                      isRunning: vm.isRunning,
                      onClear: vm.clearQuickSnapGarment,
                    ),
                  ] else if (selectedGarments.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    _SelectedGarmentsStrip(
                      selectedGarments: selectedGarments,
                      isRunning: vm.isRunning,
                      onRemove: vm.toggleGarment,
                      onClearAll: vm.clearSelection,
                    ),
                  ],
                  const SizedBox(height: 8),
                  _GarmentPickerTray(
                    selectedCategory: _selectedCategory,
                    selectedCategories: selectedCategories,
                    filtered: filtered,
                    selectedIds: selectedIds,
                    isRunning: vm.isRunning,
                    onQuickSnap: canQuickSnap && !vm.isRunning
                        ? () => _handleQuickSnap(vm)
                        : null,
                    onSelectCategory: (cat) =>
                        setState(() => _selectedCategory = cat),
                    onToggleGarment: vm.toggleGarment,
                  ),
                  const SizedBox(height: 12),
                  _RunTryOnCta(
                    vm: vm,
                    onPressed: vm.canTriggerTryOn
                        ? () => _handleRunTryOn(vm)
                        : null,
                  ),
                ],
              ],
            ),
          );
        },
      ),
    );

    if (widget.roomLaunch == null) return bodyContent;

    final launch = widget.roomLaunch!;
    return Scaffold(
      backgroundColor: colors.runway,
      appBar: AppBar(
        backgroundColor: colors.runway,
        elevation: 0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              header: true,
              child: Text(
                'Thử đồ · ${launch.lookTitle}',
                style: textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            Text(
              launch.isHost
                  ? launch.roomTitle
                  : '${launch.roomTitle} · Thử riêng (không chiếu lên phòng)',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: textTheme.bodySmall?.copyWith(color: colors.warmUmber),
            ),
          ],
        ),
      ),
      body: bodyContent,
    );
  }

  Widget _buildRoomProjectionCard(
    BuildContext context,
    TryOnViewModel vm,
    RoomTryOnLaunchConfig launch,
  ) {
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;

    if (!launch.isHost) {
      return Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: colors.softStone,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: colors.hairlineSand),
        ),
        child: Text(
          'Chế độ thử riêng cho bạn — ảnh không tự động chiếu lên phòng chung.',
          style: textTheme.bodySmall?.copyWith(color: colors.warmUmber),
        ),
      );
    }

    final needsShareConsent = vm.mode == TryOnPersonMode.personalPhoto;
    final canProject =
        !_isProjecting && (!needsShareConsent || _projectShareConsent);

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colors.canvas,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colors.terracotta),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(
              'Chiếu kết quả lên phòng chung',
              style: textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Ảnh thử đồ sẽ hiển thị trực tiếp trên ${launch.lookTitle} để mọi người cùng xem & bình chọn.',
            style: textTheme.bodySmall?.copyWith(color: colors.warmUmber),
          ),
          if (needsShareConsent) ...[
            const SizedBox(height: 6),
            CheckboxListTile(
              key: const Key('project_share_consent_checkbox'),
              value: _projectShareConsent,
              onChanged: _isProjecting
                  ? null
                  : (v) => setState(() => _projectShareConsent = v ?? false),
              controlAffinity: ListTileControlAffinity.leading,
              contentPadding: EdgeInsets.zero,
              title: Text(
                'Tôi đồng ý chiếu ảnh thử đồ cá nhân lên phòng chung',
                style: textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w600),
              ),
            ),
          ],
          const SizedBox(height: 10),
          TactileButton(
            key: const Key('project_result_to_room_button'),
            label: 'Chiếu ảnh AI lên ${launch.lookTitle}',
            icon: const Icon(Icons.cast_rounded),
            expanded: true,
            isLoading: _isProjecting,
            onPressed: canProject
                ? () async {
                    setState(() => _isProjecting = true);
                    final ok = await launch.onProjectToRoom(
                      garments: vm.selectedGarments,
                      personMode: vm.mode,
                      selectedModel: vm.selectedModel,
                      beforeBytes: vm.beforeBytes!,
                      resultBytes: vm.resultBytes!,
                      shareConsentConfirmed:
                          !needsShareConsent || _projectShareConsent,
                    );
                    if (!context.mounted) return;
                    setState(() => _isProjecting = false);
                    if (ok) {
                      ScaffoldMessenger.of(context)
                        ..hideCurrentSnackBar()
                        ..showSnackBar(
                          SnackBar(
                            content: Text(
                              'Đã chiếu ảnh AI lên ${launch.lookTitle}!',
                            ),
                          ),
                        );
                      Navigator.of(context).pop();
                    }
                  }
                : null,
          ),
        ],
      ),
    );
  }
}

class _TopHeaderBar extends StatelessWidget {
  const _TopHeaderBar({required this.mode, required this.onSelectMode});

  final TryOnPersonMode mode;
  final ValueChanged<TryOnPersonMode>? onSelectMode;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final textScale = MediaQuery.textScalerOf(context).scale(1);

    return LayoutBuilder(
      builder: (context, constraints) {
        final stackVertically = constraints.maxWidth < 360 || textScale > 1.2;
        final title = Semantics(
          header: true,
          child: Text(
            'Thử đồ AI',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: textTheme.headlineLarge,
          ),
        );
        final switcher = FittedBox(
          fit: BoxFit.scaleDown,
          child: _CompactModeSwitcher(mode: mode, onSelect: onSelectMode),
        );

        if (stackVertically) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              title,
              const SizedBox(height: 8),
              Align(alignment: Alignment.centerLeft, child: switcher),
            ],
          );
        }

        return Row(
          children: [
            Expanded(child: title),
            const SizedBox(width: 8),
            switcher,
          ],
        );
      },
    );
  }
}

class _CompactModeSwitcher extends StatelessWidget {
  const _CompactModeSwitcher({required this.mode, required this.onSelect});

  final TryOnPersonMode mode;
  final ValueChanged<TryOnPersonMode>? onSelect;

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: colors.warmPebble,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: colors.hairlineSand),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _SegmentPill(
            key: const Key('mode_standard_model'),
            label: 'Mẫu chuẩn',
            selected: mode == TryOnPersonMode.standardModel,
            onTap: onSelect == null
                ? null
                : () => onSelect!(TryOnPersonMode.standardModel),
          ),
          _SegmentPill(
            key: const Key('mode_personal_photo'),
            label: 'Ảnh tôi',
            selected: mode == TryOnPersonMode.personalPhoto,
            onTap: onSelect == null
                ? null
                : () => onSelect!(TryOnPersonMode.personalPhoto),
          ),
        ],
      ),
    );
  }
}

class _SegmentPill extends StatelessWidget {
  const _SegmentPill({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;
    return Semantics(
      button: true,
      enabled: onTap != null,
      selected: selected,
      onTap: onTap,
      label: label,
      excludeSemantics: true,
      child: Material(
        color: selected ? colors.espressoBlack : Colors.transparent,
        borderRadius: BorderRadius.circular(999),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48, minWidth: 74),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Center(
                child: Text(
                  label,
                  style: textTheme.labelMedium?.copyWith(
                    color: selected ? colors.canvas : colors.charcoalInk,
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

class _SelectedGarmentsStrip extends StatelessWidget {
  const _SelectedGarmentsStrip({
    required this.selectedGarments,
    required this.isRunning,
    required this.onRemove,
    required this.onClearAll,
  });

  final List<GarmentItem> selectedGarments;
  final bool isRunning;
  final ValueChanged<GarmentItem> onRemove;
  final VoidCallback onClearAll;

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;
    final scale = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 2.0);

    return SizedBox(
      height: 48 + (scale - 1.0) * 18,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          for (var i = 0; i < selectedGarments.length; i++) ...[
            if (i > 0) const SizedBox(width: 6),
            _SelectedGarmentChip(
              key: Key('tryon_selected_chip_${selectedGarments[i].id}'),
              item: selectedGarments[i],
              onRemove: isRunning
                  ? null
                  : () => onRemove(selectedGarments[i]),
            ),
          ],
          if (selectedGarments.length > 1 && !isRunning) ...[
            const SizedBox(width: 6),
            TextButton(
              key: const Key('tryon_clear_selection_button'),
              style: TextButton.styleFrom(
                minimumSize: const Size(48, 48),
                foregroundColor: colors.warmUmber,
              ),
              onPressed: onClearAll,
              child: Text('Xóa chọn', style: textTheme.labelMedium),
            ),
          ],
        ],
      ),
    );
  }
}

class _SelectedGarmentChip extends StatelessWidget {
  const _SelectedGarmentChip({
    super.key,
    required this.item,
    required this.onRemove,
  });

  final GarmentItem item;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;

    return Semantics(
      button: true,
      enabled: onRemove != null,
      onTap: onRemove,
      label: 'Bỏ ${item.name}',
      excludeSemantics: true,
      child: Material(
        color: colors.terracottaWash,
        shape: StadiumBorder(
          side: BorderSide(color: colors.terracotta.withValues(alpha: 0.65)),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onRemove,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 112),
                    child: Text(
                      item.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.labelMedium?.copyWith(
                        color: colors.deepTerracottaInk,
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Icon(
                    Icons.close_rounded,
                    size: 16,
                    color: colors.deepTerracottaInk,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _QuickSnapSelectedBanner extends StatelessWidget {
  const _QuickSnapSelectedBanner({
    required this.snap,
    required this.isRunning,
    required this.onClear,
  });

  final QuickSnapGarment snap;
  final bool isRunning;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;

    return Align(
      alignment: Alignment.centerLeft,
      child: Semantics(
        button: true,
        enabled: !isRunning,
        onTap: isRunning ? null : onClear,
        label: 'Bỏ đồ vừa chụp ${snap.label}',
        excludeSemantics: true,
        child: Material(
          key: const Key('tryon_quick_snap_chip'),
          color: colors.terracottaWash,
          shape: StadiumBorder(
            side: BorderSide(color: colors.terracotta),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: isRunning ? null : onClear,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.photo_camera_outlined,
                      size: 16,
                      color: colors.deepTerracottaInk,
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        'Vừa chụp · ${snap.label}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.labelMedium?.copyWith(
                          color: colors.deepTerracottaInk,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Icon(
                      Icons.close_rounded,
                      size: 16,
                      color: colors.deepTerracottaInk,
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
}

class _GarmentPickerTray extends StatelessWidget {
  const _GarmentPickerTray({
    required this.selectedCategory,
    required this.selectedCategories,
    required this.filtered,
    required this.selectedIds,
    required this.isRunning,
    this.onQuickSnap,
    required this.onSelectCategory,
    required this.onToggleGarment,
  });

  final String selectedCategory;
  final Set<String> selectedCategories;
  final List<GarmentItem> filtered;
  final Set<String> selectedIds;
  final bool isRunning;
  final VoidCallback? onQuickSnap;
  final ValueChanged<String> onSelectCategory;
  final ValueChanged<GarmentItem> onToggleGarment;

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;
    final categoryHeight =
        MediaQuery.textScalerOf(context).scale(48).clamp(48.0, 72.0);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: categoryHeight,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              if (onQuickSnap != null) ...[
                _QuickSnapCategoryButton(onTap: onQuickSnap!),
                const SizedBox(width: 6),
              ],
              _CategoryGlyphTab(
                key: const Key('tryon_cat_all'),
                label: 'Tất cả',
                category: WardrobeCatalog.allCategory,
                selected: selectedCategory == WardrobeCatalog.allCategory,
                hasSelectedItem: false,
                onTap: () => onSelectCategory(WardrobeCatalog.allCategory),
              ),
              for (final spec in AtelierCabinetCatalog.cabinets)
                if (TryOnService.mapGarmentCategory(spec.category) != null) ...[
                  const SizedBox(width: 6),
                  _CategoryGlyphTab(
                    key: Key('tryon_cat_${spec.category}'),
                    label: spec.label,
                    category: spec.category,
                    selected: selectedCategory == spec.category,
                    hasSelectedItem: selectedCategories.contains(spec.category),
                    onTap: () => onSelectCategory(spec.category),
                  ),
                ],
            ],
          ),
        ),
        const SizedBox(height: 8),
        filtered.isEmpty
            ? ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 76),
                child: Center(
                  child: Text(
                    'Không có món đồ nào trong danh mục này.',
                    textAlign: TextAlign.center,
                    style: textTheme.bodySmall?.copyWith(
                      color: colors.warmUmber,
                    ),
                  ),
                ),
              )
            : SizedBox(
                height: 76,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: filtered.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 8),
                  itemBuilder: (context, index) {
                    final item = filtered[index];
                    return _MinimalGarmentCard(
                      item: item,
                      selected: selectedIds.contains(item.id),
                      onTap: isRunning ? null : () => onToggleGarment(item),
                    );
                  },
                ),
              ),
      ],
    );
  }
}

class _QuickSnapCategoryButton extends StatelessWidget {
  const _QuickSnapCategoryButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;

    return Semantics(
      button: true,
      onTap: onTap,
      label: 'Chụp ướm ngay',
      excludeSemantics: true,
      child: Tooltip(
        message: 'Chụp ướm ngay',
        excludeFromSemantics: true,
        child: Material(
          key: const Key('tryon_quick_snap_button'),
          color: colors.terracottaWash,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(color: colors.terracotta),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: SizedBox(
              width: 48,
              height: 48,
              child: Icon(
                Icons.add_a_photo_outlined,
                size: 20,
                color: colors.deepTerracottaInk,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CategoryGlyphTab extends StatelessWidget {
  const _CategoryGlyphTab({
    super.key,
    required this.label,
    required this.category,
    required this.selected,
    required this.hasSelectedItem,
    required this.onTap,
  });

  final String label;
  final String category;
  final bool selected;
  final bool hasSelectedItem;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    final fg = selected ? colors.canvas : colors.charcoalInk;

    return Semantics(
      button: true,
      selected: selected,
      onTap: onTap,
      label: label,
      excludeSemantics: true,
      child: Tooltip(
        message: label,
        excludeFromSemantics: true,
        child: Material(
          color: selected ? colors.espressoBlack : colors.warmPebble,
          borderRadius: BorderRadius.circular(14),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: SizedBox(
              width: 48,
              height: 48,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  if (category == WardrobeCatalog.allCategory)
                    Icon(Icons.grid_view_rounded, size: 20, color: fg)
                  else
                    AtelierCategoryGlyph(
                      category: category,
                      color: fg,
                      size: 20,
                    ),
                  if (hasSelectedItem)
                    Positioned(
                      top: 6,
                      right: 6,
                      child: Container(
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(
                          color: selected
                              ? colors.terracotta
                              : colors.deepTerracottaInk,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _MinimalGarmentCard extends StatelessWidget {
  const _MinimalGarmentCard({
    required this.item,
    required this.selected,
    required this.onTap,
  });

  final GarmentItem item;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;

    return Semantics(
      button: true,
      enabled: onTap != null,
      selected: selected,
      onTap: onTap,
      label: '${item.name}, ${WardrobeCatalog.categoryLabel(item.category)}',
      excludeSemantics: true,
      child: Tooltip(
        message: item.name,
        excludeFromSemantics: true,
        child: Material(
          color: selected ? colors.terracottaWash : colors.oakInterior,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(
              color: selected ? colors.terracotta : colors.hairlineSand,
              width: selected ? 2 : 1,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: SizedBox(
              width: 74,
              height: 74,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Padding(
                    padding: const EdgeInsets.all(6),
                    child: GarmentImage(item: item, fit: BoxFit.contain),
                  ),
                  if (selected)
                    Positioned(
                      top: 5,
                      right: 5,
                      child: Container(
                        width: 18,
                        height: 18,
                        decoration: BoxDecoration(
                          color: colors.deepTerracottaInk,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          Icons.check_rounded,
                          size: 12,
                          color: colors.canvas,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _RunTryOnCta extends StatelessWidget {
  const _RunTryOnCta({required this.vm, required this.onPressed});

  final TryOnViewModel vm;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final count = vm.selectedGarments.length;
    final label = vm.hasQuickSnapGarment
        ? 'Mặc thử đồ vừa chụp'
        : count > 1
        ? 'Mặc thử cả bộ ($count món)'
        : 'Mặc thử AI';
    return TactileButton(
      key: const Key('run_tryon_button'),
      label: label,
      icon: const Icon(Icons.auto_awesome_outlined),
      variant: ClosetButtonVariant.aiAccent,
      expanded: true,
      isLoading: vm.isRunning,
      onPressed: onPressed,
    );
  }
}

class _EmptyTryOnWardrobeCard extends StatelessWidget {
  const _EmptyTryOnWardrobeCard({
    required this.onAddGarment,
    this.onQuickSnap,
  });

  final VoidCallback onAddGarment;
  final VoidCallback? onQuickSnap;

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
              'Chưa có món đồ phù hợp để thử',
              style: textTheme.titleSmall,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Hãy thêm Áo, Quần, Chân váy, Váy liền, Áo khoác, Giày hoặc Phụ kiện vào tủ đồ.',
            style: textTheme.bodySmall,
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              TactileButton(
                key: const Key('tryon_add_garment_button'),
                label: 'Thêm đồ vào tủ',
                icon: const Icon(Icons.add_rounded),
                onPressed: onAddGarment,
              ),
              if (onQuickSnap != null)
                TactileButton(
                  key: const Key('tryon_empty_quick_snap_button'),
                  label: 'Chụp ướm ngay',
                  icon: const Icon(Icons.photo_camera_outlined),
                  variant: ClosetButtonVariant.aiAccent,
                  onPressed: onQuickSnap,
                ),
            ],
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
      padding: const EdgeInsets.fromLTRB(14, 4, 4, 4),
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
                style: Theme.of(
                  context,
                ).textTheme.bodySmall?.copyWith(color: colors.crimson),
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
