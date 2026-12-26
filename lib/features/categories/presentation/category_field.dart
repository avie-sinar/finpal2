import 'package:finance_planner/core/widgets/category_icons.dart';
import 'package:finance_planner/core/widgets/picker_field.dart';
import 'package:finance_planner/features/categories/domain/category.dart';
import 'package:material_ui/material_ui.dart';

/// Picks a category from a list with its icon and colour; sub-categories sit
/// inset under their parent. With [emptyLabel] the list starts with an entry
/// that clears the choice.
class CategoryField extends StatelessWidget {
  const CategoryField({
    required this.categories,
    required this.value,
    required this.onChanged,
    this.label = 'Category',
    this.emptyLabel,
    this.placeholder = 'Choose a category',
    this.helperText,
    this.errorText,
    super.key,
  });

  final List<FinanceCategory> categories;
  final String? value;
  final ValueChanged<String?> onChanged;
  final String label;
  final String? emptyLabel;
  final String placeholder;
  final String? helperText;
  final String? errorText;

  @override
  Widget build(BuildContext context) {
    final byId = {for (final c in categories) c.id: c};
    final ordered = <FinanceCategory>[];
    final placed = <String>{};
    for (final parent in categories.where((c) => c.parentId == null)) {
      ordered.add(parent);
      placed.add(parent.id);
      for (final child in categories.where((c) => c.parentId == parent.id)) {
        ordered.add(child);
        placed.add(child.id);
      }
    }
    for (final other in categories) {
      if (!placed.contains(other.id)) ordered.add(other);
    }
    PickerOption<String> option(FinanceCategory c) {
      final parent = c.parentId == null ? null : byId[c.parentId];
      return PickerOption(
        value: c.id,
        label: parent == null ? c.name : '${parent.name} › ${c.name}',
        sheetLabel: c.name,
        icon: iconForKey(c.iconKey),
        color: c.colorValue == null ? null : Color(c.colorValue!),
        indent: parent != null,
      );
    }

    return PickerField<String>(
      label: label,
      value: value,
      emptyLabel: emptyLabel,
      placeholder: placeholder,
      helperText: helperText,
      errorText: errorText,
      searchable: categories.length > 8,
      options: [for (final c in ordered) option(c)],
      onChanged: onChanged,
    );
  }
}
