import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../../data/repositories/wardrobe_repository.dart';
import '../../../../data/services/closet_api_client.dart';
import '../../../../data/services/cloudinary_media_service.dart';
import '../../../../data/services/garment_photo_picker.dart';
import '../../../../data/services/garment_recognition_service.dart';
import '../../../../data/services/server_config_store.dart';
import '../../../../data/services/subject_segmentation_service.dart';
import '../../../../domain/models/wardrobe_catalog.dart';
import '../../../core/theme/closet_colors.dart';
import '../../../core/theme/closet_typography.dart';
import '../../../core/widgets/server_config_sheet.dart';
import '../../../core/widgets/tactile_button.dart';
import '../../auth/view_models/auth_view_model.dart';
import '../view_models/closet_view_model.dart';
import '../view_models/garment_editor_view_model.dart';

class GarmentEditorScreen extends StatefulWidget {
  const GarmentEditorScreen({
    super.key,
    this.garmentId,
    this.initialCategory,
  });

  final String? garmentId;
  final String? initialCategory;

  @override
  State<GarmentEditorScreen> createState() => _GarmentEditorScreenState();
}

class _GarmentEditorScreenState extends State<GarmentEditorScreen> {
  late final GarmentEditorViewModel _vm;
  late final TextEditingController _nameController;
  late final TextEditingController _subcategoryController;
  late final TextEditingController _priceController;
  final _detailInputController = TextEditingController();
  final _styleTagInputController = TextEditingController();

  bool _advancedExpanded = false;
  int _lastSyncedRevision = 0;

  @override
  void initState() {
    super.initState();
    final authVm = context.read<AuthViewModel>();
    final closetVm = context.read<ClosetViewModel>();
    final initialItem = widget.garmentId != null
        ? closetVm.itemById(widget.garmentId!)
        : null;

    _vm = GarmentEditorViewModel(
      uid: authVm.user?.uid ?? '',
      wardrobeRepository: context.read<WardrobeRepository>(),
      mediaUploadService: context.read<MediaUploadService>(),
      recognitionService: context.read<GarmentRecognitionService>(),
      segmentationService: context.read<SubjectSegmentationService>(),
      photoPicker: context.read<GarmentPhotoPicker>(),
      initialItem: initialItem,
      initialCategory: widget.initialCategory,
    );

    _nameController = TextEditingController(text: _vm.name);
    _subcategoryController = TextEditingController(text: _vm.subcategory);
    _priceController = TextEditingController(text: _vm.priceText);
    _vm.addListener(_onVmChanged);
  }

  void _onVmChanged() {
    if (_vm.aiFillRevision != _lastSyncedRevision) {
      _lastSyncedRevision = _vm.aiFillRevision;
      _syncController(_nameController, _vm.name);
      _syncController(_subcategoryController, _vm.subcategory);
      _syncController(_priceController, _vm.priceText);
    }
  }

  void _syncController(TextEditingController controller, String nextText) {
    if (controller.text == nextText) return;
    controller.value = TextEditingValue(
      text: nextText,
      selection: TextSelection.collapsed(offset: nextText.length),
    );
  }

  @override
  void dispose() {
    _vm.removeListener(_onVmChanged);
    _vm.dispose();
    _nameController.dispose();
    _subcategoryController.dispose();
    _priceController.dispose();
    _detailInputController.dispose();
    _styleTagInputController.dispose();
    super.dispose();
  }

  Future<void> _handleSave() async {
    FocusScope.of(context).unfocus();
    final isEdit = _vm.isEditMode;
    final ok = await _vm.save();
    if (!ok || !mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          isEdit ? 'Đã lưu thay đổi món đồ.' : 'Đã thêm món đồ mới vào tủ.',
        ),
      ),
    );
    context.pop();
  }

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider<GarmentEditorViewModel>.value(
      value: _vm,
      child: Consumer<GarmentEditorViewModel>(
        builder: (context, vm, _) {
          final colors = context.closetColors;
          final textTheme = Theme.of(context).textTheme;
          final disableAnimations = MediaQuery.disableAnimationsOf(context);

          return Scaffold(
            appBar: AppBar(
              title: Text(vm.isEditMode ? 'Chỉnh sửa món đồ' : 'Thêm món đồ'),
            ),
            body: SafeArea(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
                children: [
                  _PhotoStudioCard(vm: vm),
                  if (vm.notice != null) ...[
                    const SizedBox(height: 12),
                    _EditorNoticeBanner(notice: vm.notice!),
                  ],
                  if (vm.errorMessage != null) ...[
                    const SizedBox(height: 12),
                    _EditorErrorBanner(
                      message: vm.errorMessage!,
                      onDismiss: vm.clearError,
                    ),
                  ],
                  const SizedBox(height: 20),
                  _SectionCard(
                    title: 'Thông tin chính',
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        TextField(
                          key: const Key('editor_name_field'),
                          controller: _nameController,
                          onChanged: vm.setName,
                          enabled: !vm.isSaving,
                          maxLength: 120,
                          textInputAction: TextInputAction.next,
                          decoration: const InputDecoration(
                            labelText: 'Tên món đồ *',
                            hintText: 'VD: Áo sơ mi linen trắng tay dài',
                            counterText: '',
                          ),
                        ),
                        const SizedBox(height: 18),
                        Text('Danh mục *', style: textTheme.labelLarge),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final code
                                in WardrobeCatalog.editableCategories)
                              _SelectChip(
                                key: Key('editor_category_$code'),
                                label: WardrobeCatalog.categoryLabel(code),
                                selected: vm.category == code,
                                onTap: vm.isSaving
                                    ? null
                                    : () => vm.setCategory(code),
                              ),
                          ],
                        ),
                        const SizedBox(height: 18),
                        Row(
                          children: [
                            Text('Màu sắc', style: textTheme.labelLarge),
                            const SizedBox(width: 8),
                            Text(
                              '(${vm.colors.length}/${GarmentEditorViewModel.maxColors})',
                              style: ClosetTypography.tabular(
                                textTheme.labelSmall,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final entry
                                in WardrobeCatalog.colorLabels.entries)
                              _SelectChip(
                                key: Key('editor_color_${entry.key}'),
                                label: entry.value,
                                swatch: WardrobeCatalog.colorSwatch(entry.key),
                                selected: vm.colors.contains(entry.key),
                                onTap: vm.isSaving
                                    ? null
                                    : () => vm.toggleColor(entry.key),
                              ),
                          ],
                        ),
                        const SizedBox(height: 18),
                        Text('Dịp mặc phù hợp', style: textTheme.labelLarge),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final entry
                                in WardrobeCatalog.occasionLabels.entries)
                              _SelectChip(
                                key: Key('editor_occasion_${entry.key}'),
                                label: entry.value,
                                selected: vm.occasions.contains(entry.key),
                                onTap: vm.isSaving
                                    ? null
                                    : () => vm.toggleOccasion(entry.key),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  _AdvancedSectionCard(
                    expanded: _advancedExpanded,
                    summaryChips: vm.advancedSummaryChips,
                    disableAnimations: disableAnimations,
                    onToggle: () => setState(
                      () => _advancedExpanded = !_advancedExpanded,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        TextField(
                          key: const Key('editor_subcategory_field'),
                          controller: _subcategoryController,
                          onChanged: vm.setSubcategory,
                          enabled: !vm.isSaving,
                          maxLength: 60,
                          decoration: const InputDecoration(
                            labelText: 'Loại cụ thể',
                            hintText: 'VD: Áo polo dệt kim, quần ống rộng...',
                            counterText: '',
                          ),
                        ),
                        const SizedBox(height: 16),
                        Text('Họa tiết', style: textTheme.labelLarge),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final entry
                                in WardrobeCatalog.patternLabels.entries)
                              _SelectChip(
                                label: entry.value,
                                selected: vm.pattern == entry.key,
                                onTap: vm.isSaving
                                    ? null
                                    : () => vm.setPattern(entry.key),
                              ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        Text('Phom dáng', style: textTheme.labelLarge),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final entry
                                in WardrobeCatalog.fitLabels.entries)
                              _SelectChip(
                                label: entry.value,
                                selected: vm.fit == entry.key,
                                onTap: vm.isSaving
                                    ? null
                                    : () => vm.setFit(entry.key),
                              ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        Text('Độ trang trọng', style: textTheme.labelLarge),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final entry
                                in WardrobeCatalog.formalityLabels.entries)
                              _SelectChip(
                                label: entry.value,
                                selected: vm.formality == entry.key,
                                onTap: vm.isSaving
                                    ? null
                                    : () => vm.setFormality(entry.key),
                              ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        Text('Độ dày thời tiết', style: textTheme.labelLarge),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final entry
                                in WardrobeCatalog.weatherWeightLabels.entries)
                              _SelectChip(
                                label: entry.value,
                                selected: vm.weatherWeight == entry.key,
                                onTap: vm.isSaving
                                    ? null
                                    : () => vm.setWeatherWeight(entry.key),
                              ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        _TagEditorField(
                          label: 'Chi tiết nổi bật',
                          hintText: 'VD: Cổ đức, túi ngực, khóa kéo...',
                          controller: _detailInputController,
                          tags: vm.details,
                          maxTags: GarmentEditorViewModel.maxDetails,
                          enabled: !vm.isSaving,
                          onAdd: (value) {
                            vm.addDetail(value);
                            _detailInputController.clear();
                          },
                          onRemove: vm.removeDetail,
                        ),
                        const SizedBox(height: 16),
                        _TagEditorField(
                          label: 'Thẻ phong cách',
                          hintText: 'VD: Tối giản, thanh lịch, năng động...',
                          controller: _styleTagInputController,
                          tags: vm.styleTags,
                          maxTags: GarmentEditorViewModel.maxStyleTags,
                          enabled: !vm.isSaving,
                          onAdd: (value) {
                            vm.addStyleTag(value);
                            _styleTagInputController.clear();
                          },
                          onRemove: vm.removeStyleTag,
                        ),
                        const SizedBox(height: 16),
                        TextField(
                          key: const Key('editor_price_field'),
                          controller: _priceController,
                          onChanged: vm.setPriceText,
                          enabled: !vm.isSaving,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Giá mua (tùy chọn, VNĐ)',
                            hintText: 'VD: 450000',
                            helperText:
                                'Chỉ dùng để tính chi phí mỗi lần mặc (cost-per-wear).',
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            bottomNavigationBar: Container(
              decoration: BoxDecoration(
                color: colors.canvas,
                border: Border(top: BorderSide(color: colors.hairlineSand)),
              ),
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 14),
                  child: TactileButton(
                    key: const Key('editor_save_button'),
                    label: vm.isEditMode ? 'Lưu thay đổi' : 'Lưu vào tủ đồ',
                    icon: const Icon(Icons.check_rounded),
                    expanded: true,
                    isLoading: vm.isSaving,
                    onPressed: vm.isBusy ? null : _handleSave,
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _PhotoStudioCard extends StatelessWidget {
  const _PhotoStudioCard({required this.vm});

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
                  _SelectChip(
                    key: const Key('editor_toggle_cutout'),
                    label: 'Đã tách nền',
                    selected: vm.useCutout,
                    onTap: vm.isBusy ? null : () => vm.setUseCutout(true),
                  ),
                  _SelectChip(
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

class _SectionCard extends StatelessWidget {
  const _SectionCard({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.canvas,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colors.hairlineSand),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(title, style: textTheme.headlineSmall),
          ),
          const SizedBox(height: 14),
          child,
        ],
      ),
    );
  }
}

class _AdvancedSectionCard extends StatelessWidget {
  const _AdvancedSectionCard({
    required this.expanded,
    required this.summaryChips,
    required this.disableAnimations,
    required this.onToggle,
    required this.child,
  });

  final bool expanded;
  final List<String> summaryChips;
  final bool disableAnimations;
  final VoidCallback onToggle;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;

    return Container(
      decoration: BoxDecoration(
        color: colors.canvas,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colors.hairlineSand),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            button: true,
            expanded: expanded,
            child: InkWell(
              key: const Key('editor_advanced_toggle'),
              onTap: onToggle,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 56),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Thuộc tính chi tiết',
                              style: textTheme.headlineSmall,
                            ),
                            if (!expanded && summaryChips.isEmpty)
                              Padding(
                                padding: const EdgeInsets.only(top: 2),
                                child: Text(
                                  'Họa tiết, phom dáng, độ dày, giá mua...',
                                  style: textTheme.bodySmall?.copyWith(
                                    color: colors.warmUmber,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      Icon(
                        expanded
                            ? Icons.expand_less_rounded
                            : Icons.expand_more_rounded,
                        color: colors.charcoalInk,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (!expanded && summaryChips.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final label in summaryChips)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: colors.softStone,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        label,
                        style: textTheme.labelSmall?.copyWith(
                          color: colors.charcoalInk,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          AnimatedSize(
            duration: disableAnimations
                ? Duration.zero
                : const Duration(milliseconds: 200),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: expanded
                ? Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                    child: child,
                  )
                : const SizedBox.shrink(),
          ),
        ],
      ),
    );
  }
}

class _SelectChip extends StatelessWidget {
  const _SelectChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.swatch,
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;
  final Color? swatch;

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;

    return Semantics(
      selected: selected,
      button: true,
      enabled: onTap != null,
      child: Material(
        color: selected ? colors.espressoBlack : colors.warmPebble,
        shape: const StadiumBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (swatch != null) ...[
                    Container(
                      width: 14,
                      height: 14,
                      decoration: BoxDecoration(
                        color: swatch,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: selected
                              ? colors.canvas.withValues(alpha: 0.7)
                              : colors.parchmentOutline,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                  ],
                  Text(
                    label,
                    style: textTheme.labelMedium?.copyWith(
                      color: selected ? colors.canvas : colors.charcoalInk,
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

class _TagEditorField extends StatelessWidget {
  const _TagEditorField({
    required this.label,
    required this.hintText,
    required this.controller,
    required this.tags,
    required this.maxTags,
    required this.enabled,
    required this.onAdd,
    required this.onRemove,
  });

  final String label;
  final String hintText;
  final TextEditingController controller;
  final List<String> tags;
  final int maxTags;
  final bool enabled;
  final ValueChanged<String> onAdd;
  final ValueChanged<String> onRemove;

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;
    final canAddMore = enabled && tags.length < maxTags;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(label, style: textTheme.labelLarge),
            const SizedBox(width: 8),
            Text(
              '(${tags.length}/$maxTags)',
              style: ClosetTypography.tabular(textTheme.labelSmall),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: controller,
                enabled: canAddMore,
                textInputAction: TextInputAction.done,
                onSubmitted: (value) {
                  if (canAddMore) onAdd(value);
                },
                decoration: InputDecoration(
                  labelText: 'Thêm $label',
                  hintText: hintText,
                ),
              ),
            ),
            const SizedBox(width: 8),
            IconButton.filledTonal(
              tooltip: 'Thêm $label',
              onPressed: canAddMore ? () => onAdd(controller.text) : null,
              style: IconButton.styleFrom(
                minimumSize: const Size(48, 48),
                backgroundColor: colors.softStone,
                foregroundColor: colors.charcoalInk,
              ),
              icon: const Icon(Icons.add_rounded),
            ),
          ],
        ),
        if (tags.isNotEmpty) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final tag in tags)
                Semantics(
                  button: true,
                  enabled: enabled,
                  label: 'Xóa $tag',
                  child: Material(
                    color: colors.softStone,
                    shape: const StadiumBorder(),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: enabled ? () => onRemove(tag) : null,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(
                          minHeight: 48,
                          minWidth: 48,
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 10,
                          ),
                          child: ExcludeSemantics(
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  tag,
                                  style: textTheme.labelMedium?.copyWith(
                                    color: colors.charcoalInk,
                                  ),
                                ),
                                if (enabled) ...[
                                  const SizedBox(width: 6),
                                  Icon(
                                    Icons.close_rounded,
                                    size: 16,
                                    color: colors.warmUmber,
                                  ),
                                ],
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
        ],
      ],
    );
  }
}

class _EditorNoticeBanner extends StatelessWidget {
  const _EditorNoticeBanner({required this.notice});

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

class _EditorErrorBanner extends StatelessWidget {
  const _EditorErrorBanner({required this.message, required this.onDismiss});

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
