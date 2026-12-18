import 'package:finance_planner/core/money/money.dart';

enum AccountType {
  cash,
  bank,
  ewallet,
  card,
  savings;

  String get label => switch (this) {
        AccountType.cash => 'Cash',
        AccountType.bank => 'Bank account',
        AccountType.ewallet => 'E-wallet',
        AccountType.card => 'Credit or debit card',
        AccountType.savings => 'Savings',
      };

  static AccountType fromDb(String value) =>
      AccountType.values.firstWhere((type) => type.name == value);
}

/// Somewhere money is held. Every account has exactly one currency, and every
/// transaction on it is in that currency.
class FinanceAccount {
  const FinanceAccount({
    required this.id,
    required this.name,
    required this.type,
    required this.currencyCode,
    required this.openingBalance,
    required this.sortOrder,
    required this.isArchived,
  });

  final String id;
  final String name;
  final AccountType type;
  final String currencyCode;
  final Money openingBalance;
  final int sortOrder;
  final bool isArchived;
}

/// An account together with its balance computed from its transactions.
class AccountBalance {
  const AccountBalance({required this.account, required this.balance});

  final FinanceAccount account;
  final Money balance;
}
