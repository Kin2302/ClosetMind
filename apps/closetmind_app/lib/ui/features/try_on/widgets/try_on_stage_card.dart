import 'package:flutter/material.dart';

import '../../../../data/services/garment_photo_picker.dart';
import '../../../../data/services/try_on_service.dart';
import '../../../core/theme/atelier_motion.dart';
import '../../../core/theme/closet_colors.dart';
import '../../../core/widgets/atelier_illustration_slot.dart';
import '../../../core/widgets/tactile_button.dart';
import '../view_models/try_on_view_model.dart';
import 'before_after_slider.dart';

/// Clean Editorial portrait stage card for Virtual Try-On.
///
/// Houses Idle preview (standard model / personal photo / empty picker),
/// 1:1 [BeforeAfterSlider] result, and Storytelling Loading vignette.
class TryOnStageCard extends StatelessWidget {
  const TryOnStageCard({super.key, required this.vm, this.onSaveResult});

  final TryOnViewModel vm;
  final VoidCallback? onSaveResult;

  static const BorderRadius _cardRadius = BorderRadius.all(Radius.circular(20));

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;

    return Column(
      mainAxisSize: MainAxisSize.max,
      children: [
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final maxH = constraints.maxHeight;
              final maxW = constraints.maxWidth;
              final targetW = (maxH * 0.75).clamp(200.0, maxW);

              return Center(
                child: Container(
                  key: const Key('tryon_stage_card'),
                  width: targetW,
                  height: maxH,
                  decoration: BoxDecoration(
                    color: colors.softStone,
                    borderRadius: _cardRadius,
                    border: Border.all(color: colors.hairlineSand),
                    boxShadow: [
                      BoxShadow(
                        color: colors.charcoalInk.withValues(alpha: 0.05),
                        blurRadius: 14,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: ClipRRect(
                    borderRadius: _cardRadius,
                    child: _StageViewportContent(
                      vm: vm,
                      cardRadius: _cardRadius,
                      viewportHeight: maxH,
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 8),
        _StageFooterControls(vm: vm, onSaveResult: onSaveResult),
        if (!vm.isRunning && vm.sessionHistory.isNotEmpty) ...[
          const SizedBox(height: 6),
          _SessionHistoryStrip(vm: vm),
        ],
        if (vm.lastPartialNotice != null) ...[
          const SizedBox(height: 6),
          Semantics(
            container: true,
            liveRegion: true,
            child: Container(
              key: const Key('tryon_partial_notice'),
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: colors.softStone,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: colors.hairlineSand),
              ),
              child: Text(
                vm.lastPartialNotice!,
                style: textTheme.bodySmall?.copyWith(color: colors.charcoalInk),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _StageViewportContent extends StatelessWidget {
  const _StageViewportContent({
    required this.vm,
    required this.cardRadius,
    required this.viewportHeight,
  });

  final TryOnViewModel vm;
  final BorderRadius cardRadius;
  final double viewportHeight;

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);

    Widget stageChild;
    if (vm.isRunning) {
      final isCompact = viewportHeight < 290;
      final illustrationSize = (viewportHeight * 0.46).clamp(96.0, 176.0);
      final stageIndex = switch (vm.stage) {
        TryOnProgressStage.preparingImages => 0,
        TryOnProgressStage.processingGpu => 1,
        TryOnProgressStage.completed => 2,
        TryOnProgressStage.idle => 0,
      };

      stageChild = ColoredBox(
        key: const ValueKey('tryon_state_running'),
        color: colors.runway,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Center(
              child: SingleChildScrollView(
                padding: EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: isCompact ? 10 : 16,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AtelierIllustrationSlot(
                      scene: AtelierScene.tryOnLoading,
                      size: illustrationSize,
                      compact: isCompact,
                    ),
                    SizedBox(height: isCompact ? 8 : 12),
                    Semantics(
                      container: true,
                      liveRegion: true,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            vm.stage == TryOnProgressStage.processingGpu
                                ? 'Bước 2/3: Đang ướm trang phục...'
                                : 'Bước 1/3: Đang chuẩn bị trang phục...',
                            textAlign: TextAlign.center,
                            style: textTheme.titleSmall?.copyWith(
                              color: colors.charcoalInk,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 8),
                          ExcludeSemantics(
                            child: _ThreeDotProgressRow(activeStep: stageIndex),
                          ),
                        ],
                      ),
                    ),
                    SizedBox(height: isCompact ? 10 : 14),
                    TactileButton(
                      key: const Key('cancel_tryon_button'),
                      label: 'Hủy',
                      variant: ClosetButtonVariant.secondary,
                      onPressed: vm.cancelTryOn,
                    ),
                  ],
                ),
              ),
            ),
            if (!disableAnimations)
              const IgnorePointer(
                child: ExcludeSemantics(child: _TryOnScanningBeam()),
              ),
          ],
        ),
      );
    } else if (vm.hasResult) {
      stageChild = BeforeAfterSlider(
        key: const Key('before_after_slider'),
        beforeBytes: vm.beforeBytes!,
        afterBytes: vm.resultBytes!,
        fillParent: true,
        borderRadius: cardRadius,
      );
    } else if (vm.mode == TryOnPersonMode.standardModel) {
      stageChild = Image.asset(
        vm.selectedModel.assetPath,
        key: ValueKey('tryon_state_model_${vm.selectedModel.id}'),
        fit: BoxFit.cover,
        alignment: Alignment.topCenter,
        cacheWidth: 900,
        filterQuality: FilterQuality.medium,
        semanticLabel: vm.selectedModel.label,
        errorBuilder: (_, _, _) => Center(
          child: Text(vm.selectedModel.label, style: textTheme.bodyMedium),
        ),
      );
    } else if (vm.personalPhoto != null) {
      stageChild = Image.memory(
        vm.personalPhoto!.bytes,
        key: ValueKey('tryon_state_personal_${vm.personalPhoto!.path}'),
        fit: BoxFit.cover,
        alignment: Alignment.topCenter,
        cacheWidth: 900,
        filterQuality: FilterQuality.medium,
        semanticLabel: 'Ảnh cá nhân bạn đã chọn',
      );
    } else {
      stageChild = ColoredBox(
        key: const ValueKey('tryon_state_empty'),
        color: colors.softStone,
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: colors.canvas,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: colors.hairlineSand),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.lock_outline_rounded,
                        size: 14,
                        color: colors.deepSage,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        'Lưu trên máy',
                        style: textTheme.labelMedium?.copyWith(
                          color: colors.deepSage,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Icon(
                  Icons.person_outline_rounded,
                  size: 42,
                  color: colors.warmUmber,
                ),
                const SizedBox(height: 8),
                Text(
                  'Chọn ảnh toàn thân rõ nét',
                  textAlign: TextAlign.center,
                  style: textTheme.titleSmall?.copyWith(
                    color: colors.charcoalInk,
                  ),
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  alignment: WrapAlignment.center,
                  children: [
                    TactileButton(
                      key: const Key('pick_personal_gallery'),
                      label: 'Thư viện',
                      icon: const Icon(Icons.photo_library_outlined),
                      variant: ClosetButtonVariant.secondary,
                      onPressed: () => vm.pickPersonalPhoto(PhotoSource.gallery),
                    ),
                    TactileButton(
                      key: const Key('pick_personal_camera'),
                      label: 'Chụp mới',
                      icon: const Icon(Icons.photo_camera_outlined),
                      variant: ClosetButtonVariant.secondary,
                      onPressed: () => vm.pickPersonalPhoto(PhotoSource.camera),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
    }

    return AnimatedSwitcher(
      duration: disableAnimations ? Duration.zero : AtelierMotion.standard,
      switchInCurve: AtelierMotion.easeOut,
      switchOutCurve: AtelierMotion.easeIn,
      child: stageChild,
    );
  }
}

class _TryOnScanningBeam extends StatefulWidget {
  const _TryOnScanningBeam();

  @override
  State<_TryOnScanningBeam> createState() => _TryOnScanningBeamState();
}

class _TryOnScanningBeamState extends State<_TryOnScanningBeam>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    return LayoutBuilder(
      builder: (context, constraints) {
        final h = constraints.maxHeight;
        return AnimatedBuilder(
          animation: _controller,
          builder: (context, _) {
            final y = (h - 56) * Curves.easeInOut.transform(_controller.value);
            return Stack(
              fit: StackFit.expand,
              children: [
                Positioned(
                  top: y,
                  left: 0,
                  right: 0,
                  height: 56,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          colors.terracotta.withValues(alpha: 0.0),
                          colors.terracotta.withValues(alpha: 0.16),
                          colors.terracotta.withValues(alpha: 0.0),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }
}

class _ThreeDotProgressRow extends StatelessWidget {
  const _ThreeDotProgressRow({required this.activeStep});

  final int activeStep;

  static const _labels = ['Chuẩn bị', 'Ướm đồ', 'Hoàn tất'];

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;

    return Wrap(
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 6,
      runSpacing: 4,
      children: [
        for (var i = 0; i < _labels.length; i++) ...[
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: i < activeStep
                      ? colors.deepSage
                      : i == activeStep
                      ? colors.terracotta
                      : colors.hairlineSand,
                ),
              ),
              const SizedBox(width: 4),
              Text(
                _labels[i],
                style: textTheme.labelSmall?.copyWith(
                  letterSpacing: 0.2,
                  color: i == activeStep
                      ? colors.deepTerracottaInk
                      : colors.warmUmber,
                  fontWeight: i == activeStep
                      ? FontWeight.w700
                      : FontWeight.w500,
                ),
              ),
            ],
          ),
          if (i < _labels.length - 1)
            Text(
              '·',
              style: textTheme.labelSmall?.copyWith(color: colors.warmUmber),
            ),
        ],
      ],
    );
  }
}

class _StageFooterControls extends StatelessWidget {
  const _StageFooterControls({required this.vm, this.onSaveResult});

  final TryOnViewModel vm;
  final VoidCallback? onSaveResult;

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;

    if (vm.isRunning) {
      return const SizedBox.shrink();
    }

    if (vm.hasResult) {
      return Wrap(
        alignment: WrapAlignment.center,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        runSpacing: 6,
        children: [
          if (vm.resultFromCache)
            Container(
              key: const Key('tryon_cache_badge'),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: colors.sageMist,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                'Đã cache',
                style: textTheme.labelMedium?.copyWith(color: colors.deepSage),
              ),
            ),
          TextButton.icon(
            key: const Key('save_tryon_result_button'),
            style: TextButton.styleFrom(
              minimumSize: const Size(48, 48),
              foregroundColor: colors.deepTerracottaInk,
            ),
            onPressed: vm.isSavingResult ? null : onSaveResult,
            icon: vm.isSavingResult
                ? SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: colors.deepTerracottaInk,
                    ),
                  )
                : const Icon(Icons.download_rounded, size: 18),
            label: Text(vm.isSavingResult ? 'Đang lưu...' : 'Lưu ảnh'),
          ),
          TextButton.icon(
            key: const Key('close_tryon_result_button'),
            style: TextButton.styleFrom(
              minimumSize: const Size(48, 48),
              foregroundColor: colors.charcoalInk,
            ),
            onPressed: vm.clearResult,
            icon: const Icon(Icons.replay_rounded, size: 18),
            label: const Text('Xem ảnh gốc'),
          ),
        ],
      );
    }

    if (vm.mode == TryOnPersonMode.standardModel) {
      return Wrap(
        alignment: WrapAlignment.center,
        spacing: 8,
        runSpacing: 6,
        children: [
          for (final preset in kStandardTryOnModels)
            _ModelPresetPill(
              preset: preset,
              selected: vm.selectedModel.id == preset.id,
              onTap: () => vm.selectModel(preset),
            ),
        ],
      );
    }

    if (vm.personalPhoto != null) {
      return SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: colors.sageMist,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.lock_outline_rounded,
                    size: 14,
                    color: colors.deepSage,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    'Lưu trên máy',
                    style: textTheme.labelMedium?.copyWith(
                      color: colors.deepSage,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 6),
            TextButton.icon(
              key: const Key('pick_personal_gallery'),
              style: TextButton.styleFrom(
                minimumSize: const Size(48, 48),
                foregroundColor: colors.charcoalInk,
              ),
              onPressed: () => vm.pickPersonalPhoto(PhotoSource.gallery),
              icon: const Icon(Icons.photo_library_outlined, size: 18),
              label: const Text('Đổi ảnh'),
            ),
            IconButton(
              key: const Key('pick_personal_camera'),
              tooltip: 'Chụp ảnh mới',
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              onPressed: () => vm.pickPersonalPhoto(PhotoSource.camera),
              icon: Icon(
                Icons.photo_camera_outlined,
                color: colors.charcoalInk,
              ),
            ),
          ],
        ),
      );
    }

    return const SizedBox.shrink();
  }
}

class _ModelPresetPill extends StatelessWidget {
  const _ModelPresetPill({
    required this.preset,
    required this.selected,
    required this.onTap,
  });

  final TryOnModelPreset preset;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;
    final shortLabel = preset.id == 'female' ? 'Mẫu nữ' : 'Mẫu nam';

    return Semantics(
      button: true,
      selected: selected,
      onTap: onTap,
      label: preset.label,
      excludeSemantics: true,
      child: Material(
        key: Key('model_preset_${preset.id}'),
        color: selected ? colors.espressoBlack : colors.warmPebble,
        shape: StadiumBorder(
          side: BorderSide(
            color: selected ? colors.espressoBlack : colors.hairlineSand,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 72, minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Center(
                widthFactor: 1,
                heightFactor: 1,
                child: Text(
                  shortLabel,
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

class _SessionHistoryStrip extends StatelessWidget {
  const _SessionHistoryStrip({required this.vm});

  final TryOnViewModel vm;

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;
    final entries = vm.sessionHistory;

    return SizedBox(
      key: const Key('tryon_session_history_strip'),
      height: 54,
      child: Row(
        children: [
          Text(
            'Đã thử',
            style: textTheme.labelSmall?.copyWith(color: colors.warmUmber),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: entries.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (context, index) {
                final entry = entries[index];
                final isSelected =
                    vm.hasResult && vm.activeHistoryId == entry.id;
                final label = entry.garmentNames.isNotEmpty
                    ? 'Xem lại lần thử ${entry.garmentNames.join(", ")}'
                    : 'Xem lại lần thử ${index + 1}';

                return Semantics(
                  button: true,
                  selected: isSelected,
                  label: label,
                  child: Tooltip(
                    message: label,
                    child: InkWell(
                      key: Key('tryon_history_item_${entry.id}'),
                      onTap: () => vm.selectHistoryEntry(entry.id),
                      borderRadius: BorderRadius.circular(10),
                      child: Container(
                        width: 48,
                        height: 52,
                        padding: const EdgeInsets.all(2),
                        decoration: BoxDecoration(
                          color: colors.canvas,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: isSelected
                                ? colors.terracotta
                                : colors.hairlineSand,
                            width: isSelected ? 2 : 1,
                          ),
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(7),
                          child: Image.memory(
                            entry.resultBytes,
                            fit: BoxFit.cover,
                            alignment: Alignment.topCenter,
                            cacheWidth: 160,
                            filterQuality: FilterQuality.low,
                            excludeFromSemantics: true,
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
