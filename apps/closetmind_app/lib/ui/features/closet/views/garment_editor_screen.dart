import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../../data/repositories/wardrobe_repository.dart';
import '../../../../data/services/cloudinary_media_service.dart';
import '../../../../data/services/garment_embed_service.dart';
import '../../../../data/services/garment_photo_picker.dart';
import '../../../../data/services/garment_recognition_service.dart';
import '../../../../data/services/subject_segmentation_service.dart';
import '../../../../domain/models/wardrobe_catalog.dart';
import '../../../core/theme/closet_colors.dart';
import '../../../core/theme/closet_typography.dart';
import '../../../core/widgets/tactile_button.dart';
import '../../auth/view_models/auth_view_model.dart';
import '../view_models/closet_view_model.dart';
import '../view_models/garment_editor_view_model.dart';
import '../widgets/garment_editor_form_widgets.dart';
import '../widgets/garment_editor_photo_card.dart';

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
      embedService: context.read<GarmentEmbedService?>(),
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
                  GarmentPhotoStudioCard(vm: vm),
                  if (vm.notice != null) ...[
                    const SizedBox(height: 12),
                    GarmentEditorNoticeBanner(notice: vm.notice!),
                  ],
                  if (vm.errorMessage != null) ...[
                    const SizedBox(height: 12),
                    GarmentEditorErrorBanner(
                      message: vm.errorMessage!,
                      onDismiss: vm.clearError,
                    ),
                  ],
                  const SizedBox(height: 20),
                  GarmentEditorSectionCard(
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
                              GarmentSelectChip(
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
                              GarmentSelectChip(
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
                              GarmentSelectChip(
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
                  GarmentEditorAdvancedCard(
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
                              GarmentSelectChip(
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
                              GarmentSelectChip(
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
                              GarmentSelectChip(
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
                              GarmentSelectChip(
                                label: entry.value,
                                selected: vm.weatherWeight == entry.key,
                                onTap: vm.isSaving
                                    ? null
                                    : () => vm.setWeatherWeight(entry.key),
                              ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        GarmentTagEditorField(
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
                        GarmentTagEditorField(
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
                                'Tùy chọn, dùng để lưu thông tin giá mua của món đồ.',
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
