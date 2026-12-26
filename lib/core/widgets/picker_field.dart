import 'package:finance_planner/core/theme/app_style.dart';
import 'package:material_ui/material_ui.dart';

/// One choice in a [PickerField].
class PickerOption<T> {
  const PickerOption({
    required this.value,
    required this.label,
    this.sheetLabel,
    this.icon,
    this.iconText,
    this.color,
    this.indent = false,
  });

  final T value;

  /// What the field shows once this option is chosen.
  final String label;

  /// What the list shows, when it should differ from [label].
  final String? sheetLabel;
  final IconData? icon;

  /// Short text shown in the round badge instead of [icon] (a currency
  /// symbol, say).
  final String? iconText;
  final Color? color;

  /// Shown slightly inset, for a choice that sits inside the one above it.
  final bool indent;
}

/// Round coloured icon used for picker options.
class PickerIcon extends StatelessWidget {
  const PickerIcon({
    this.icon,
    this.text,
    this.color,
    this.size = 40,
    super.key,
  });

  final IconData? icon;
  final String? text;
  final Color? color;
  final double size;

  @override
  Widget build(BuildContext context) {
    final tint = color ?? Theme.of(context).colorScheme.primary;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: tint.withValues(alpha: 0.16),
        shape: BoxShape.circle,
      ),
      alignment: Alignment.center,
      child: text == null
          ? Icon(icon ?? Icons.circle_outlined, color: tint, size: size * 0.55)
          : Text(
              text!,
              maxLines: 1,
              style: TextStyle(
                color: tint,
                fontWeight: FontWeight.w700,
                fontSize: size * (text!.length > 2 ? 0.3 : 0.4),
              ),
            ),
    );
  }
}

/// Opens the list of [options] in a bottom sheet. Resolves to null when it is
/// dismissed, otherwise to a record holding the choice (which may itself be
/// null for the "none" entry).
Future<({T? value})?> showPickerSheet<T>(
  BuildContext context, {
  required String title,
  required List<PickerOption<T>> options,
  required T? selected,
  String? emptyLabel,
  bool searchable = false,
}) {
  return showModalBottomSheet<({T? value})>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _PickerSheet<T>(
      title: title,
      options: options,
      selected: selected,
      emptyLabel: emptyLabel,
      searchable: searchable,
    ),
  );
}

/// A field that looks like the other inputs and picks from a list of options
/// with an icon each, in a bottom sheet. With [emptyLabel], the list starts
/// with an entry that clears the choice.
class PickerField<T> extends StatelessWidget {
  const PickerField({
    required this.label,
    required this.value,
    required this.options,
    required this.onChanged,
    this.title,
    this.emptyLabel,
    this.emptyIcon = Icons.remove_circle_outline,
    this.placeholder = 'Choose',
    this.helperText,
    this.errorText,
    this.searchable = false,
    super.key,
  });

  final String label;
  final T? value;
  final List<PickerOption<T>> options;
  final ValueChanged<T?> onChanged;

  /// The sheet heading; defaults to [label].
  final String? title;
  final String? emptyLabel;
  final IconData emptyIcon;
  final String placeholder;
  final String? helperText;
  final String? errorText;
  final bool searchable;

  PickerOption<T>? get _selected {
    for (final option in options) {
      if (option.value == value) return option;
    }
    return null;
  }

  Future<void> _open(BuildContext context) async {
    final result = await showPickerSheet<T>(
      context,
      title: title ?? label,
      options: options,
      selected: _selected?.value,
      emptyLabel: emptyLabel,
      searchable: searchable,
    );
    if (result != null) onChanged(result.value);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final selected = _selected;
    final radius = BorderRadius.circular(context.appStyle.radius);
    final String shown;
    final bool muted;
    final Widget? leading;
    if (selected != null) {
      shown = selected.label;
      muted = false;
      leading = PickerIcon(
        icon: selected.icon,
        text: selected.iconText,
        color: selected.color,
        size: 28,
      );
    } else if (emptyLabel != null) {
      shown = emptyLabel!;
      muted = true;
      leading = PickerIcon(icon: emptyIcon, color: scheme.outline, size: 28);
    } else {
      shown = placeholder;
      muted = true;
      leading = null;
    }
    return Semantics(
      button: true,
      label: label,
      child: InkWell(
        borderRadius: radius,
        onTap: () => _open(context),
        child: InputDecorator(
          isEmpty: false,
          decoration: InputDecoration(
            labelText: label,
            helperText: helperText,
            errorText: errorText,
            errorMaxLines: 3,
            prefixIcon: leading == null
                ? null
                : Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: leading,
                  ),
            prefixIconConstraints: const BoxConstraints(minWidth: 52),
            suffixIcon: Icon(
              Icons.keyboard_arrow_down,
              color: scheme.onSurfaceVariant,
            ),
          ),
          child: Text(
            shown,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: text.bodyLarge?.copyWith(
              color: muted ? scheme.onSurfaceVariant : null,
            ),
          ),
        ),
      ),
    );
  }
}

class _PickerSheet<T> extends StatefulWidget {
  const _PickerSheet({
    required this.title,
    required this.options,
    required this.selected,
    required this.emptyLabel,
    required this.searchable,
  });

  final String title;
  final List<PickerOption<T>> options;
  final T? selected;
  final String? emptyLabel;
  final bool searchable;

  @override
  State<_PickerSheet<T>> createState() => _PickerSheetState<T>();
}

class _PickerSheetState<T> extends State<_PickerSheet<T>> {
  String _query = '';

  void _choose(T? value) =>
      Navigator.of(context).pop<({T? value})>((value: value));

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final query = _query.trim().toLowerCase();
    final visible = [
      for (final option in widget.options)
        if (query.isEmpty || option.label.toLowerCase().contains(query)) option,
    ];
    final showEmpty = widget.emptyLabel != null && query.isEmpty;

    Widget tile({
      required String label,
      required bool selected,
      required VoidCallback onTap,
      IconData? icon,
      String? iconText,
      Color? color,
      bool indent = false,
    }) => ListTile(
      contentPadding: EdgeInsets.only(left: indent ? 32 : 16, right: 16),
      leading: PickerIcon(icon: icon, text: iconText, color: color, size: 36),
      title: Text(label),
      trailing: selected
          ? Icon(Icons.check_circle, color: scheme.primary)
          : null,
      selected: selected,
      selectedTileColor: scheme.primary.withValues(alpha: 0.08),
      onTap: onTap,
    );

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.75,
        ),
        child: Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.of(context).viewInsets.bottom,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                child: Text(widget.title, style: text.titleLarge),
              ),
              if (widget.searchable)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: TextField(
                    onChanged: (value) => setState(() => _query = value),
                    decoration: const InputDecoration(
                      hintText: 'Search',
                      prefixIcon: Icon(Icons.search),
                    ),
                  ),
                ),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  padding: const EdgeInsets.only(bottom: 12),
                  children: [
                    if (showEmpty)
                      tile(
                        label: widget.emptyLabel!,
                        selected: widget.selected == null,
                        icon: Icons.remove_circle_outline,
                        color: scheme.outline,
                        onTap: () => _choose(null),
                      ),
                    for (final option in visible)
                      tile(
                        label: option.sheetLabel ?? option.label,
                        selected: option.value == widget.selected,
                        icon: option.icon,
                        iconText: option.iconText,
                        color: option.color,
                        indent: option.indent && query.isEmpty,
                        onTap: () => _choose(option.value),
                      ),
                    if (visible.isEmpty)
                      const Padding(
                        padding: EdgeInsets.all(24),
                        child: Center(child: Text('Nothing matches')),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
