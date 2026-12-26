import 'package:material_ui/material_ui.dart';

/// Wraps a list row so a long press starts selecting and, while selecting, a
/// tap toggles it. The row's own `onTap` should do the toggling when
/// [selecting] is true (the screen decides), this only adds the long press
/// and the selected look.
class SelectionRow extends StatelessWidget {
  const SelectionRow({
    required this.selected,
    required this.selecting,
    required this.onLongPress,
    required this.child,
    super.key,
  });

  final bool selected;
  final bool selecting;
  final VoidCallback onLongPress;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return GestureDetector(
      onLongPress: onLongPress,
      child: Stack(
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              color: selected
                  ? scheme.primary.withValues(alpha: 0.14)
                  : Colors.transparent,
            ),
            position: DecorationPosition.background,
            child: child,
          ),
          if (selecting)
            Positioned(
              left: 6,
              top: 6,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: selected ? scheme.primary : scheme.surface,
                    border: Border.all(
                      color: selected ? scheme.primary : scheme.outline,
                      width: 1.5,
                    ),
                  ),
                  child: SizedBox(
                    width: 20,
                    height: 20,
                    child: selected
                        ? Icon(Icons.check, size: 14, color: scheme.onPrimary)
                        : null,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// The app bar shown while rows are selected: close, how many, select all,
/// and the screen's own actions.
AppBar selectionAppBar({
  required int count,
  required bool allSelected,
  required VoidCallback onClose,
  required VoidCallback onToggleAll,
  required List<Widget> actions,
}) => AppBar(
  leading: IconButton(
    tooltip: 'Cancel selection',
    icon: const Icon(Icons.close),
    onPressed: onClose,
  ),
  title: Text('$count selected'),
  actions: [
    IconButton(
      tooltip: allSelected ? 'Select none' : 'Select all',
      icon: Icon(allSelected ? Icons.deselect : Icons.select_all),
      onPressed: onToggleAll,
    ),
    ...actions,
  ],
);
