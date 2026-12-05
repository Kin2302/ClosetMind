import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../domain/models/planner_models.dart';
import '../../../../domain/models/wardrobe_catalog.dart';
import '../../../core/theme/closet_colors.dart';
import '../../../core/widgets/tactile_button.dart';
import '../view_models/planner_view_model.dart';
import 'style_memory_sheet.dart';

/// Bottom sheet cấu hình lịch tuần (⚙️): số ngày, dịp mặc, gu phối, thành phố & ghi chú.
class PlannerConfigSheet extends StatefulWidget {
  const PlannerConfigSheet({super.key});

  @override
  State<PlannerConfigSheet> createState() => _PlannerConfigSheetState();
}

class _PlannerConfigSheetState extends State<PlannerConfigSheet> {
  late final TextEditingController _noteController;

  @override
  void initState() {
    super.initState();
    _noteController = TextEditingController(
      text: context.read<PlannerViewModel>().note,
    );
  }

  @override
  void dispose() {
    _noteController.dispose();
    super.dispose();
  }

  void _openStyleMemory() {
    showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => const StyleMemorySheet(),
    );
  }

  void _openCitySheet(PlannerViewModel vm) {
    showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Semantics(
                  header: true,
                  child: Text(
                    'Thời tiết theo thành phố',
                    style: Theme.of(context).textTheme.headlineMedium,
                  ),
                ),
              ),
              for (final id in [
                ...PlannerCatalog.cities.map((c) => c.id),
                PlannerCatalog.noWeatherCityId,
              ])
                ListTile(
                  title: Text(PlannerCatalog.cityLabel(id)),
                  selected: vm.memory.cityId == id,
                  trailing: vm.memory.cityId == id
                      ? const Icon(Icons.check_rounded)
                      : null,
                  onTap: () {
                    vm.setCity(id);
                    Navigator.of(sheetContext).pop();
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<PlannerViewModel>();
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: Text(
                        'Cấu hình lịch tuần',
                        style: textTheme.headlineMedium,
                      ),
                    ),
                  ),
                  TextButton.icon(
                    key: const Key('style_memory_button'),
                    style: TextButton.styleFrom(
                      minimumSize: const Size(48, 48),
                      foregroundColor: colors.deepTerracottaInk,
                    ),
                    onPressed: _openStyleMemory,
                    icon: const Icon(Icons.tune_rounded, size: 18),
                    label: const Text('Gu thời trang'),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text('Số ngày cần phối', style: textTheme.labelLarge),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: [
                  for (var n = 3; n <= 7; n++)
                    ChoiceChip(
                      key: Key('day_count_$n'),
                      label: Text('$n ngày'),
                      selected: vm.dayCount == n,
                      onSelected: (_) => vm.setDayCount(n),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              Text('Dịp mặc', style: textTheme.labelLarge),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: [
                  for (final entry in WardrobeCatalog.occasionLabels.entries)
                    ChoiceChip(
                      key: Key('occasion_chip_${entry.key}'),
                      label: Text(entry.value),
                      selected: vm.occasion == entry.key,
                      onSelected: (_) => vm.setOccasion(entry.key),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              Text('Phong cách phối', style: textTheme.labelLarge),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final entry in PlannerCatalog.stylePresets.entries)
                    ChoiceChip(
                      key: Key('preset_chip_${entry.key}'),
                      label: Text(entry.value),
                      selected: vm.memory.stylePreset == entry.key,
                      onSelected: (_) => vm.setStylePreset(entry.key),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              Align(
                alignment: Alignment.centerLeft,
                child: ActionChip(
                  key: const Key('city_chip'),
                  avatar: const Icon(Icons.place_outlined, size: 18),
                  label: Text(PlannerCatalog.cityLabel(vm.memory.cityId)),
                  tooltip: 'Chọn thành phố lấy thời tiết',
                  onPressed: () => _openCitySheet(vm),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const Key('week_note_field'),
                controller: _noteController,
                onChanged: vm.setNote,
                maxLength: 120,
                decoration: const InputDecoration(
                  labelText: 'Ghi chú (không bắt buộc)',
                  hintText: 'Ví dụ: tuần này có buổi thuyết trình',
                ),
              ),
              const SizedBox(height: 10),
              TactileButton(
                key: const Key('generate_week_button'),
                label: vm.plan == null ? 'Tạo lịch tuần' : 'Tạo lại lịch tuần',
                icon: const Icon(Icons.calendar_month_outlined),
                expanded: true,
                isLoading: vm.isGenerating,
                onPressed: vm.isBusy
                    ? null
                    : () {
                        Navigator.of(context).pop();
                        vm.generateWeek();
                      },
              ),
            ],
          ),
        ),
      ),
    );
  }
}
