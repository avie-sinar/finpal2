import 'package:finance_planner/core/widgets/picker_field.dart';
import 'package:finance_planner/features/accounts/domain/finance_account.dart';
import 'package:material_ui/material_ui.dart';

/// Colour of an account type, shared by every account picker.
Color accountTypeColor(AccountType type) => switch (type) {
  AccountType.cash => const Color(0xFF22C55E),
  AccountType.bank => const Color(0xFF3B82F6),
  AccountType.ewallet => const Color(0xFFA855F7),
  AccountType.card => const Color(0xFFF59E0B),
  AccountType.savings => const Color(0xFF14B8A6),
};

/// Icon of an account type, shared by every account picker.
IconData accountTypeIcon(AccountType type) => switch (type) {
  AccountType.cash => Icons.payments_outlined,
  AccountType.bank => Icons.account_balance_outlined,
  AccountType.ewallet => Icons.phone_android_outlined,
  AccountType.card => Icons.credit_card_outlined,
  AccountType.savings => Icons.savings_outlined,
};

/// Picks one of [accounts], each with its type icon; the same look as the
/// other pickers. With [emptyLabel] the list starts with an entry that clears
/// the choice.
class AccountField extends StatelessWidget {
  const AccountField({
    required this.accounts,
    required this.value,
    required this.onChanged,
    this.label = 'Account',
    this.showCurrency = true,
    this.emptyLabel,
    this.helperText,
    this.errorText,
    super.key,
  });

  final List<FinanceAccount> accounts;
  final String? value;
  final ValueChanged<String?> onChanged;
  final String label;

  /// Adds the currency code after each name.
  final bool showCurrency;
  final String? emptyLabel;
  final String? helperText;
  final String? errorText;

  @override
  Widget build(BuildContext context) {
    return PickerField<String>(
      label: label,
      value: value,
      helperText: helperText,
      errorText: errorText,
      emptyLabel: emptyLabel,
      placeholder: 'Choose an account',
      options: [
        for (final account in accounts)
          PickerOption<String>(
            value: account.id,
            label: showCurrency
                ? '${account.name} (${account.currencyCode})'
                : account.name,
            icon: accountTypeIcon(account.type),
            color: accountTypeColor(account.type),
          ),
      ],
      onChanged: onChanged,
    );
  }
}
