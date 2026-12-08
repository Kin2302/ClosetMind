import 'dart:ui';

import 'package:flutter/material.dart';

import '../theme/atelier_motion.dart';
import '../theme/closet_colors.dart';

/// Floating frosted-glass bottom navigation dock with 5 fixed tabs (Active Pill style).
///
/// The active tab expands into a Terracotta pill showing `icon + short label`,
/// while the 4 inactive tabs render compact icons (`>= 48x48dp` hit targets)
/// with full `Semantics` labels and `Tooltip`s.
/// Uses a single BackdropFilter for the dock itself (never inside scrollable
/// list/grid items) to preserve 60fps rendering on Android.
class FloatingNavDock extends StatelessWidget {
  const FloatingNavDock({
    super.key,
    required this.currentIndex,
    required this.onSelect,
  });

  final int currentIndex;
  final ValueChanged<int> onSelect;

  static const _items = <_DockItem>[
    _DockItem(
      label: 'Tủ đồ',
      icon: Icons.checkroom_outlined,
      activeIcon: Icons.checkroom_rounded,
    ),
    _DockItem(
      label: 'Lịch tuần',
      icon: Icons.calendar_today_outlined,
      activeIcon: Icons.calendar_today_rounded,
    ),
    _DockItem(
      label: 'Thử đồ AI',
      icon: Icons.auto_awesome_outlined,
      activeIcon: Icons.auto_awesome_rounded,
      isAiCenter: true,
    ),
    _DockItem(
      label: 'Phòng chung',
      icon: Icons.groups_outlined,
      activeIcon: Icons.groups_rounded,
    ),
    _DockItem(
      label: 'Thống kê',
      icon: Icons.insights_outlined,
      activeIcon: Icons.insights_rounded,
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    return Padding(
      padding: EdgeInsets.fromLTRB(14, 0, 14, bottomInset + 14),
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(999),
          boxShadow: [
            BoxShadow(
              color: colors.charcoalInk.withValues(alpha: 0.08),
              blurRadius: 24,
              offset: const Offset(0, 10),
            ),
          ],
        ),
        child: RepaintBoundary(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 62),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                  decoration: BoxDecoration(
                    color: const Color(0xD6FFFFFF),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: colors.hairlineSand.withValues(alpha: 0.85),
                    ),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      for (var i = 0; i < _items.length; i++)
                        if (currentIndex == i)
                          Flexible(
                            child: _DockButton(
                              key: Key('dock_tab_$i'),
                              item: _items[i],
                              selected: true,
                              onTap: () => onSelect(i),
                            ),
                          )
                        else
                          _DockButton(
                            key: Key('dock_tab_$i'),
                            item: _items[i],
                            selected: false,
                            onTap: () => onSelect(i),
                          ),
                    ],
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

class _DockButton extends StatelessWidget {
  const _DockButton({
    super.key,
    required this.item,
    required this.selected,
    required this.onTap,
  });

  final _DockItem item;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    final labelStyle = Theme.of(context).textTheme.labelMedium;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final duration = disableAnimations
        ? Duration.zero
        : const Duration(milliseconds: 220);

    return Semantics(
      selected: selected,
      button: true,
      label: item.label,
      child: Tooltip(
        message: item.label,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: () {
              if (!selected) AtelierHaptics.selection();
              onTap();
            },
            borderRadius: BorderRadius.circular(999),
            child: ExcludeSemantics(
              child: AnimatedContainer(
                duration: duration,
                curve: Curves.easeOutCubic,
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                padding: selected
                    ? const EdgeInsets.symmetric(horizontal: 14, vertical: 10)
                    : const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: selected ? colors.deepTerracottaInk : Colors.transparent,
                  borderRadius: BorderRadius.circular(999),
                ),
              child: selected
                  ? Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          item.activeIcon,
                          size: 20,
                          color: colors.canvas,
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            item.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: labelStyle?.copyWith(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.2,
                              color: colors.canvas,
                            ),
                          ),
                        ),
                      ],
                    )
                  : Center(
                      widthFactor: 1,
                      heightFactor: 1,
                      child: item.isAiCenter
                          ? Container(
                              width: 34,
                              height: 34,
                              decoration: BoxDecoration(
                                color: colors.terracottaWash,
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: colors.terracotta.withValues(
                                    alpha: 0.55,
                                  ),
                                ),
                              ),
                              child: Icon(
                                item.icon,
                                size: 18,
                                color: colors.deepTerracottaInk,
                              ),
                            )
                          : Icon(
                              item.icon,
                              size: 22,
                              color: colors.warmUmber,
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

class _DockItem {
  const _DockItem({
    required this.label,
    required this.icon,
    required this.activeIcon,
    this.isAiCenter = false,
  });

  final String label;
  final IconData icon;
  final IconData activeIcon;
  final bool isAiCenter;
}
