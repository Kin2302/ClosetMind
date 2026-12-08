import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../domain/models/garment_item.dart';
import '../../../../domain/models/planner_models.dart';
import '../../../../domain/models/travel_packing_models.dart';
import '../../../../domain/models/wardrobe_catalog.dart';
import '../../../core/theme/closet_colors.dart';
import '../../../core/widgets/tactile_button.dart';
import '../view_models/planner_view_model.dart';
import 'anchor_item_picker.dart';

/// Bottom sheet thiết lập Vali Du lịch AI: điểm đến, số ngày, concept, nhu cầu riêng và dịp từng ngày.
class TravelPackConfigSheet extends StatefulWidget {
  const TravelPackConfigSheet({super.key});

  @override
  State<TravelPackConfigSheet> createState() => _TravelPackConfigSheetState();
}

class _TravelPackConfigSheetState extends State<TravelPackConfigSheet> {
  late final TextEditingController _destinationController;
  late final TextEditingController _needsController;
  bool _perDayExpanded = false;

  @override
  void initState() {
    super.initState();
    final vm = context.read<PlannerViewModel>();
    _destinationController = TextEditingController(text: vm.travelDestination);
    _needsController = TextEditingController(text: vm.travelUserNeeds);
  }

  @override
  void dispose() {
    _destinationController.dispose();
    _needsController.dispose();
    super.dispose();
  }

  Future<void> _pickStartDate(PlannerViewModel vm) async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final picked = await showDatePicker(
      context: context,
      initialDate: vm.travelStartDate,
      firstDate: today,
      lastDate: today.add(const Duration(days: 365)),
    );
    if (picked != null) {
      vm.setTravelStartDate(picked);
    }
  }

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<PlannerViewModel>();
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final isFarFuture = vm.travelStartDate.difference(today).inDays > 14;
    final startLabel =
        '${vm.travelStartDate.day.toString().padLeft(2, '0')}/${vm.travelStartDate.month.toString().padLeft(2, '0')}/${vm.travelStartDate.year}';
    final canSubmit =
        vm.canMakeOutfit &&
        vm.travelDestination.trim().length >= 2 &&
        !vm.isBusy;

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
              Semantics(
                header: true,
                child: Text(
                  'Thiết lập Vali Du lịch',
                  style: textTheme.headlineMedium,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'AI tự tra cứu thời tiết, văn hóa mặc và gom tối ưu đồ từ tủ của bạn.',
                style: textTheme.bodySmall,
              ),
              const SizedBox(height: 14),
              Text('Bạn sắp đi đâu?', style: textTheme.labelLarge),
              const SizedBox(height: 8),
              TextField(
                key: const Key('travel_destination_field'),
                controller: _destinationController,
                onChanged: vm.setTravelDestination,
                maxLength: 120,
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.place_outlined),
                  counterText: '',
                  hintText: 'VD: Đà Lạt, Hội An, Sa Pa, Tokyo...',
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final city in kPopularTravelDestinations)
                    ChoiceChip(
                      label: Text(city),
                      selected:
                          vm.travelDestination.trim().toLowerCase() ==
                          city.toLowerCase(),
                      onSelected: (_) {
                        _destinationController.text = city;
                        vm.setTravelDestination(city);
                      },
                    ),
                ],
              ),
              const SizedBox(height: 14),
              Text('Ngày khởi hành', style: textTheme.labelLarge),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  ActionChip(
                    key: const Key('travel_start_date_chip'),
                    avatar: const Icon(Icons.event_outlined, size: 18),
                    label: Text(startLabel),
                    tooltip: 'Chọn ngày khởi hành',
                    onPressed: () => _pickStartDate(vm),
                  ),
                ],
              ),
              if (isFarFuture) ...[
                const SizedBox(height: 6),
                Text(
                  'Chuyến đi xa >14 ngày: AI sẽ phối theo khí hậu theo mùa.',
                  style: textTheme.bodySmall?.copyWith(
                    color: colors.deepTerracottaInk,
                  ),
                ),
              ],
              const SizedBox(height: 14),
              Text('Số ngày chuyến đi', style: textTheme.labelLarge),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: [
                  for (var n = 3; n <= 7; n++)
                    ChoiceChip(
                      key: Key('travel_day_count_$n'),
                      label: Text('$n ngày'),
                      selected: vm.travelDayCount == n,
                      onSelected: (_) => vm.setTravelDayCount(n),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              Text('Chế độ xếp vali', style: textTheme.labelLarge),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  for (final entry in kPackingModes.entries)
                    ChoiceChip(
                      key: Key('packing_mode_chip_${entry.key}'),
                      label: Text(entry.value),
                      selected: vm.travelPackingMode == entry.key,
                      onSelected: (_) => vm.setTravelPackingMode(entry.key),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              Text('Phong cách / Concept chuyến đi', style: textTheme.labelLarge),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  for (final concept in kTravelConceptPresets)
                    FilterChip(
                      label: Text(concept),
                      selected: vm.travelConcepts.contains(concept),
                      onSelected: (_) => vm.toggleTravelConcept(concept),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              TextField(
                key: const Key('travel_needs_field'),
                controller: _needsController,
                onChanged: vm.setTravelUserNeeds,
                maxLength: 240,
                decoration: const InputDecoration(
                  labelText: 'Nhu cầu riêng (không bắt buộc)',
                  hintText: 'VD: tránh giày cao gót, cần áo giữ ấm buổi tối',
                ),
              ),
              const SizedBox(height: 10),
              Text('Dịp mặc mặc định', style: textTheme.labelLarge),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  for (final entry in WardrobeCatalog.occasionLabels.entries)
                    ChoiceChip(
                      label: Text(entry.value),
                      selected: vm.travelDefaultOccasion == entry.key,
                      onSelected: (_) =>
                          vm.setTravelDefaultOccasion(entry.key),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              _TravelPerDayOverrideSection(
                expanded: _perDayExpanded,
                onToggle: () =>
                    setState(() => _perDayExpanded = !_perDayExpanded),
                vm: vm,
              ),
              const SizedBox(height: 14),
              Text('Phong cách phối tổng thể', style: textTheme.labelLarge),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final entry in PlannerCatalog.stylePresets.entries)
                    ChoiceChip(
                      label: Text(entry.value),
                      selected: vm.memory.stylePreset == entry.key,
                      onSelected: (_) => vm.setStylePreset(entry.key),
                    ),
                ],
              ),
              if (!vm.canMakeOutfit) ...[
                const SizedBox(height: 10),
                Text(
                  PlannerViewModel.missingItemsMessage,
                  style: textTheme.bodySmall?.copyWith(color: colors.crimson),
                ),
              ],
            ],
          ),
        ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
              child: TactileButton(
                key: const Key('generate_travel_pack_button'),
                label: vm.travelPlan == null
                    ? 'Xếp vali cùng AI'
                    : 'Xếp lại vali mới',
                icon: const Icon(Icons.luggage_outlined),
                expanded: true,
                isLoading: vm.isGeneratingTravel,
                onPressed: canSubmit
                    ? () {
                        Navigator.of(context).pop();
                        vm.generateTravelPack();
                      }
                    : null,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TravelPerDayOverrideSection extends StatelessWidget {
  const _TravelPerDayOverrideSection({
    required this.expanded,
    required this.onToggle,
    required this.vm,
  });

  final bool expanded;
  final VoidCallback onToggle;
  final PlannerViewModel vm;

  static const _shortWeekdays = ['T2', 'T3', 'T4', 'T5', 'T6', 'T7', 'CN'];

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;
    final startDate = vm.travelStartDate;

    return Container(
      decoration: BoxDecoration(
        color: colors.softStone.withValues(alpha: 0.65),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colors.hairlineSand),
      ),
      child: Column(
        children: [
          Semantics(
            button: true,
            expanded: expanded,
            child: InkWell(
              key: const Key('travel_per_day_toggle'),
              borderRadius: BorderRadius.circular(14),
              onTap: onToggle,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Tùy chỉnh riêng từng ngày',
                            style: textTheme.titleSmall,
                          ),
                          Text(
                            'Đổi dịp hoặc ghi chú lịch trình từng ngày đi chơi',
                            style: textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    ExcludeSemantics(
                      child: Icon(
                        expanded
                            ? Icons.expand_less_rounded
                            : Icons.expand_more_rounded,
                        color: colors.warmUmber,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (expanded) ...[
            Divider(height: 1, color: colors.hairlineSand),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
              child: Column(
                children: [
                  for (var i = 0; i < vm.travelDayCount; i++) ...[
                    if (i > 0) const SizedBox(height: 10),
                    _TravelDayOverrideRow(
                      dayIndex: i,
                      dateLabel: () {
                        final dt = DateTime(
                          startDate.year,
                          startDate.month,
                          startDate.day + i,
                        );
                        final wd = _shortWeekdays[dt.weekday - 1];
                        return 'Ngày ${i + 1} · $wd ${dt.day}/${dt.month}';
                      }(),
                      items: vm.items,
                      dayOverride: vm.travelDayOverrides[i],
                      onOccasionChanged: (occ) =>
                          vm.setTravelDayOverride(i, occasion: occ),
                      onNoteChanged: (note) =>
                          vm.setTravelDayOverride(i, note: note),
                      onAnchorsChanged: (ids) =>
                          vm.setTravelDayOverride(i, anchorItemIds: ids),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _TravelDayOverrideRow extends StatelessWidget {
  const _TravelDayOverrideRow({
    required this.dayIndex,
    required this.dateLabel,
    required this.items,
    required this.dayOverride,
    required this.onOccasionChanged,
    required this.onNoteChanged,
    required this.onAnchorsChanged,
  });

  final int dayIndex;
  final String dateLabel;
  final List<GarmentItem> items;
  final PlannerDayOverride dayOverride;
  final ValueChanged<String> onOccasionChanged;
  final ValueChanged<String> onNoteChanged;
  final ValueChanged<List<String>> onAnchorsChanged;

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: colors.canvas,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colors.hairlineSand),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(dateLabel, style: textTheme.labelLarge)),
              Semantics(
                label: 'Dịp mặc cho $dateLabel',
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    key: Key('travel_day_occasion_$dayIndex'),
                    value: WardrobeCatalog.occasionLabels.containsKey(
                      dayOverride.occasion,
                    )
                        ? dayOverride.occasion
                        : 'casual',
                    itemHeight: 48,
                    items: [
                      for (final entry in WardrobeCatalog.occasionLabels.entries)
                        DropdownMenuItem<String>(
                          value: entry.key,
                          child: Text(entry.value, style: textTheme.bodySmall),
                        ),
                    ],
                    onChanged: (val) {
                      if (val != null) onOccasionChanged(val);
                    },
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          TextFormField(
            key: Key('travel_day_note_$dayIndex'),
            initialValue: dayOverride.note,
            maxLength: 120,
            onChanged: onNoteChanged,
            decoration: const InputDecoration(
              isDense: true,
              counterText: '',
              hintText: 'Lịch trình riêng (VD: đi chùa, ăn tối sang...)',
            ),
          ),
          const SizedBox(height: 8),
          AnchorItemPicker(
            items: items,
            selectedIds: dayOverride.anchorItemIds,
            compact: true,
            onChanged: onAnchorsChanged,
          ),
        ],
      ),
    );
  }
}
