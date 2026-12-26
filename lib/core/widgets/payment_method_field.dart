import 'package:finance_planner/core/widgets/picker_field.dart';
import 'package:material_ui/material_ui.dart';

/// The payment methods a transaction, commitment or receipt can record.
const Map<String, IconData> paymentMethodIcons = {
  'Cash': Icons.payments_outlined,
  'Debit card': Icons.credit_card_outlined,
  'Credit card': Icons.credit_score_outlined,
  'Bank transfer': Icons.account_balance_outlined,
  'E-wallet': Icons.account_balance_wallet_outlined,
  'Other': Icons.more_horiz,
};

/// Picks a payment method from a list with an icon each; null means not set.
class PaymentMethodField extends StatelessWidget {
  const PaymentMethodField({
    required this.value,
    required this.onChanged,
    this.label = 'Payment method',
    this.helperText,
    super.key,
  });

  final String? value;
  final ValueChanged<String?> onChanged;
  final String label;
  final String? helperText;

  @override
  Widget build(BuildContext context) {
    // A method saved earlier that is no longer on the list still shows.
    final known = value == null || paymentMethodIcons.containsKey(value);
    return PickerField<String>(
      label: label,
      value: value,
      helperText: helperText,
      emptyLabel: 'Not set',
      options: [
        for (final entry in paymentMethodIcons.entries)
          PickerOption(
            value: entry.key,
            label: entry.key,
            icon: entry.value,
            color: const Color(0xFF3B82F6),
          ),
        if (!known)
          PickerOption(
            value: value!,
            label: value!,
            icon: Icons.more_horiz,
            color: const Color(0xFF3B82F6),
          ),
      ],
      onChanged: onChanged,
    );
  }
}
