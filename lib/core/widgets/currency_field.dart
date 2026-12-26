import 'package:finance_planner/core/money/currencies.dart';
import 'package:finance_planner/core/widgets/picker_field.dart';
import 'package:material_ui/material_ui.dart';

/// Picks a currency from a searchable list, each with its symbol; the same
/// look as the category and payment method pickers.
class CurrencyField extends StatelessWidget {
  const CurrencyField({
    required this.value,
    required this.onChanged,
    this.label = 'Currency',
    this.helperText,
    this.errorText,
    this.exclude,
    super.key,
  });

  final String? value;
  final ValueChanged<String> onChanged;
  final String label;
  final String? helperText;
  final String? errorText;

  /// A currency left out of the list (the one already in use).
  final String? exclude;

  @override
  Widget build(BuildContext context) {
    final known =
        value == null || supportedCurrencies.any((c) => c.code == value);
    return PickerField<String>(
      label: label,
      value: value,
      helperText: helperText,
      errorText: errorText,
      placeholder: 'Choose a currency',
      searchable: true,
      options: [
        for (final info in supportedCurrencies)
          if (info.code != exclude)
            PickerOption(
              value: info.code,
              label: '${info.code}  ${info.name}',
              iconText: info.symbol,
              color: const Color(0xFF0EA5E9),
            ),
        // A currency saved earlier that is no longer offered still shows.
        if (!known)
          PickerOption(
            value: value!,
            label: value!,
            iconText: value,
            color: const Color(0xFF0EA5E9),
          ),
      ],
      onChanged: (code) {
        if (code != null) onChanged(code);
      },
    );
  }
}
