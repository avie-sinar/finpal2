import 'package:finance_planner/core/dates/local_date.dart';
import 'package:finance_planner/core/theme/app_style.dart';
import 'package:material_ui/material_ui.dart';

/// A date that looks like the other input fields (same fill, corners and
/// floating label) and opens the date picker when tapped. With [onClear] and
/// a value, a clear button replaces the calendar icon.
class DateField extends StatelessWidget {
  const DateField({
    required this.label,
    required this.value,
    required this.onTap,
    this.placeholder = 'Choose a date',
    this.helperText,
    this.errorText,
    this.icon = Icons.calendar_today_outlined,
    this.onClear,
    super.key,
  });

  final String label;
  final DateTime? value;
  final VoidCallback onTap;

  /// Shown, muted, while there is no date.
  final String placeholder;
  final String? helperText;
  final String? errorText;
  final IconData icon;
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final date = value;
    final radius = BorderRadius.circular(context.appStyle.radius);
    final clearable = date != null && onClear != null;
    return Semantics(
      button: true,
      label: label,
      child: InkWell(
        borderRadius: radius,
        onTap: onTap,
        child: InputDecorator(
          isEmpty: false,
          decoration: InputDecoration(
            labelText: label,
            helperText: helperText,
            errorText: errorText,
            suffixIcon: clearable
                ? IconButton(
                    icon: const Icon(Icons.close),
                    tooltip: 'Clear date',
                    onPressed: onClear,
                  )
                : Icon(icon, color: scheme.onSurfaceVariant),
          ),
          child: Text(
            date == null ? placeholder : formatShortDate(date),
            style: text.bodyLarge?.copyWith(
              color: date == null ? scheme.onSurfaceVariant : null,
            ),
          ),
        ),
      ),
    );
  }
}
