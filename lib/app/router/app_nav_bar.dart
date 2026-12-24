import 'dart:math' as math;

import 'package:finance_planner/core/theme/appearance_controller.dart';
import 'package:finance_planner/core/theme/appearance_settings.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// One tab of the bottom bar.
class NavItemData {
  const NavItemData({
    required this.icon,
    required this.selectedIcon,
    required this.label,
  });

  final IconData icon;
  final IconData selectedIcon;
  final String label;
}

/// The bottom navigation bar: equal-width tabs. The selected tab changes the
/// colour of its icon and label, shows an accent bar above the icon, and
/// gives the icon a short shake. Whether labels show follows the Appearance
/// setting.
class AppNavBar extends ConsumerWidget {
  const AppNavBar({
    required this.items,
    required this.selectedIndex,
    required this.onSelected,
    super.key,
  });

  final List<NavItemData> items;
  final int selectedIndex;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final labels = ref.watch(appearanceProvider.select((s) => s.navLabels));
    return SizedBox(
      height: labels == NavLabelStyle.hidden ? 56 : 68,
      child: Row(
        children: [
          for (var i = 0; i < items.length; i++)
            Expanded(
              child: AppNavButton(
                item: items[i],
                selected: i == selectedIndex,
                labels: labels,
                onTap: () => onSelected(i),
              ),
            ),
        ],
      ),
    );
  }
}

class AppNavButton extends StatefulWidget {
  const AppNavButton({
    required this.item,
    required this.selected,
    required this.labels,
    required this.onTap,
    super.key,
  });

  final NavItemData item;
  final bool selected;
  final NavLabelStyle labels;
  final VoidCallback onTap;

  @override
  State<AppNavButton> createState() => _AppNavButtonState();
}

class _AppNavButtonState extends State<AppNavButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _shake = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
  );

  @override
  void didUpdateWidget(AppNavButton old) {
    super.didUpdateWidget(old);
    if (widget.selected && !old.selected) {
      // Respect the system's "remove animations" setting.
      if (!MediaQuery.disableAnimationsOf(context)) _shake.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _shake.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = widget.selected ? scheme.primary : scheme.onSurfaceVariant;
    final showLabel = switch (widget.labels) {
      NavLabelStyle.always => true,
      NavLabelStyle.selectedOnly => widget.selected,
      NavLabelStyle.hidden => false,
    };
    return Semantics(
      button: true,
      selected: widget.selected,
      label: widget.item.label,
      excludeSemantics: true,
      onTap: widget.onTap,
      child: InkWell(
        onTap: widget.onTap,
        borderRadius: BorderRadius.circular(16),
        child: Column(
          children: [
            // The accent bar above the icon.
            Align(
              alignment: Alignment.topCenter,
              child: AnimatedContainer(
                key: const ValueKey('nav-accent-bar'),
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOut,
                margin: const EdgeInsets.only(top: 4),
                width: widget.selected ? 28 : 0,
                height: 3,
                decoration: BoxDecoration(
                  color: scheme.primary,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  AnimatedBuilder(
                    animation: _shake,
                    builder: (context, child) {
                      // A few quick wiggles that fade out.
                      final t = _shake.value;
                      final angle = math.sin(t * math.pi * 4) * 0.28 * (1 - t);
                      return Transform.rotate(angle: angle, child: child);
                    },
                    child: Icon(
                      widget.selected
                          ? widget.item.selectedIcon
                          : widget.item.icon,
                      size: 24,
                      color: color,
                    ),
                  ),
                  if (showLabel)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      // One line always, so every tab sits at the same height
                      // however long its name is.
                      child: SizedBox(
                        height: 16,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            widget.item.label,
                            maxLines: 1,
                            softWrap: false,
                            style: Theme.of(context).textTheme.labelSmall
                                ?.copyWith(
                                  color: color,
                                  fontWeight: widget.selected
                                      ? FontWeight.w600
                                      : FontWeight.w500,
                                ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
