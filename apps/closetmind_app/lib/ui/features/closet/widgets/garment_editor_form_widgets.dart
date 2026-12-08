import 'package:flutter/material.dart';

import '../../../core/theme/closet_colors.dart';
import '../../../core/theme/closet_typography.dart';

class GarmentEditorSectionCard extends StatelessWidget {
  const GarmentEditorSectionCard({
    super.key,
    required this.title,
    required this.child,
  });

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

class GarmentEditorAdvancedCard extends StatelessWidget {
  const GarmentEditorAdvancedCard({
    super.key,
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

class GarmentSelectChip extends StatelessWidget {
  const GarmentSelectChip({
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

class GarmentTagEditorField extends StatelessWidget {
  const GarmentTagEditorField({
    super.key,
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
