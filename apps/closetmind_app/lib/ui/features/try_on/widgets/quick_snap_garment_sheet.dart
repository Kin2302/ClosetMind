import 'package:flutter/material.dart';

import '../../../../data/services/garment_photo_picker.dart';
import '../../../../domain/models/garment_recognition_result.dart';
import '../../../core/theme/closet_colors.dart';
import '../../../core/widgets/tactile_button.dart';
import '../view_models/try_on_view_model.dart';

Future<QuickSnapGarment?> showQuickSnapGarmentSheet(
  BuildContext context, {
  required PickedPhoto photo,
  required Future<GarmentRecognitionResult?> Function(PickedPhoto photo)
  onRecognize,
}) {
  return showModalBottomSheet<QuickSnapGarment>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (_) =>
        _QuickSnapGarmentSheet(photo: photo, onRecognize: onRecognize),
  );
}

class _QuickSnapGarmentSheet extends StatefulWidget {
  const _QuickSnapGarmentSheet({
    required this.photo,
    required this.onRecognize,
  });

  final PickedPhoto photo;
  final Future<GarmentRecognitionResult?> Function(PickedPhoto photo)
  onRecognize;

  @override
  State<_QuickSnapGarmentSheet> createState() => _QuickSnapGarmentSheetState();
}

class _QuickSnapGarmentSheetState extends State<_QuickSnapGarmentSheet> {
  String _category = 'top';
  String _photoType = 'flat-lay';
  String _label = 'Đồ vừa chụp';
  bool _isRecognizing = true;
  bool _userEditedCategory = false;
  String? _statusNote;

  @override
  void initState() {
    super.initState();
    _runRecognition();
  }

  Future<void> _runRecognition() async {
    final result = await widget.onRecognize(widget.photo);
    if (!mounted) return;
    setState(() {
      _isRecognizing = false;
      if (result == null) {
        _statusNote = 'Chọn nhanh loại đồ bên dưới để ướm ngay.';
        return;
      }
      final trimmedName = result.name.trim();
      if (trimmedName.isNotEmpty) {
        _label = trimmedName;
      }
      if (!_userEditedCategory && result.category != 'unknown') {
        _category = TryOnViewModel.mapRecognizedCategoryToQuickSnap(
          result.category,
        );
      }
      if (result.imageStatus == 'multiple') {
        _statusNote =
            'Ảnh có nhiều món — chọn đúng món bạn muốn ướm bên dưới.';
      } else if (trimmedName.isNotEmpty) {
        _statusNote = 'AI gợi ý: $trimmedName';
      } else {
        _statusNote = 'AI đã nhận diện xong — kiểm tra lại bên dưới.';
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    return Container(
      decoration: BoxDecoration(
        color: colors.canvas,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        border: Border.all(color: colors.hairlineSand),
      ),
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(20, 12, 20, bottomInset + 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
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
            const SizedBox(height: 14),
            Semantics(
              header: true,
              child: Text(
                'Xác nhận món đồ vừa chụp',
                style: textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: colors.softStone,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: colors.hairlineSand),
              ),
              child: Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Image.memory(
                      widget.photo.bytes,
                      width: 72,
                      height: 88,
                      fit: BoxFit.cover,
                      semanticLabel: 'Ảnh món đồ vừa chụp',
                      errorBuilder: (_, _, _) => Container(
                        width: 72,
                        height: 88,
                        color: colors.warmPebble,
                        alignment: Alignment.center,
                        child: Icon(
                          Icons.checkroom_rounded,
                          color: colors.warmUmber,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Semantics(
                      container: true,
                      liveRegion: true,
                      child: Row(
                        children: [
                          if (_isRecognizing) ...[
                            ExcludeSemantics(
                              child: SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: colors.deepTerracottaInk,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                          ],
                          Expanded(
                            child: Text(
                              _isRecognizing
                                  ? 'AI đang nhận diện loại đồ...'
                                  : (_statusNote ??
                                        'Chọn nhanh loại đồ bên dưới để ướm ngay.'),
                              style: textTheme.bodySmall?.copyWith(
                                color: colors.charcoalInk,
                                fontWeight: _isRecognizing
                                    ? FontWeight.w500
                                    : FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'Bạn muốn ướm món nào?',
              style: textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: _OptionPill(
                    key: const Key('quick_snap_cat_top'),
                    label: 'Áo / Khoác',
                    selected: _category == 'top',
                    onTap: () => setState(() {
                      _category = 'top';
                      _userEditedCategory = true;
                    }),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _OptionPill(
                    key: const Key('quick_snap_cat_pants'),
                    label: 'Quần / Váy',
                    selected: _category == 'pants',
                    onTap: () => setState(() {
                      _category = 'pants';
                      _userEditedCategory = true;
                    }),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _OptionPill(
                    key: const Key('quick_snap_cat_dress'),
                    label: 'Đầm / Bộ',
                    selected: _category == 'dress',
                    onTap: () => setState(() {
                      _category = 'dress';
                      _userEditedCategory = true;
                    }),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Text(
              'Kiểu ảnh chụp',
              style: textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: _OptionPill(
                    key: const Key('quick_snap_type_flatlay'),
                    label: 'Đồ treo / Trải',
                    selected: _photoType == 'flat-lay',
                    onTap: () => setState(() => _photoType = 'flat-lay'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _OptionPill(
                    key: const Key('quick_snap_type_model'),
                    label: 'Trên người / Ma-nơ-canh',
                    selected: _photoType == 'model',
                    onTap: () => setState(() => _photoType = 'model'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    key: const Key('quick_snap_cancel_button'),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(48, 48),
                      foregroundColor: colors.charcoalInk,
                      side: BorderSide(color: colors.hairlineSand),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Đóng'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 2,
                  child: TactileButton(
                    key: const Key('quick_snap_confirm_button'),
                    label: 'Ướm thử ngay',
                    icon: const Icon(Icons.auto_awesome_outlined),
                    variant: ClosetButtonVariant.aiAccent,
                    expanded: true,
                    onPressed: () {
                      Navigator.of(context).pop(
                        QuickSnapGarment(
                          photo: widget.photo,
                          category: _category,
                          garmentPhotoType: _photoType,
                          label: _label,
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _OptionPill extends StatelessWidget {
  const _OptionPill({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;

    return Semantics(
      button: true,
      selected: selected,
      onTap: onTap,
      label: label,
      excludeSemantics: true,
      child: Material(
        color: selected ? colors.terracottaWash : colors.warmPebble,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(
            color: selected ? colors.terracotta : colors.hairlineSand,
            width: selected ? 1.5 : 1,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              child: Center(
                child: Text(
                  label,
                  textAlign: TextAlign.center,
                  style: textTheme.labelMedium?.copyWith(
                    color: selected
                        ? colors.deepTerracottaInk
                        : colors.charcoalInk,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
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
