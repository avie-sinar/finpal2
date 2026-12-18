import 'package:finance_planner/core/money/money.dart';

enum TxType {
  income,
  expense,
  transfer;

  String get label => switch (this) {
        TxType.income => 'Income',
        TxType.expense => 'Expense',
        TxType.transfer => 'Transfer',
      };

  static TxType fromDb(String value) =>
      TxType.values.firstWhere((type) => type.name == value);
}

/// Whether the total was typed in or calculated from the items.
enum TotalMode {
  manual('manual'),
  fromItems('from_items');

  const TotalMode(this.dbValue);

  final String dbValue;

  static TotalMode fromDb(String value) =>
      TotalMode.values.firstWhere((mode) => mode.dbValue == value);
}

/// One line of an itemised transaction.
class LedgerItem {
  const LedgerItem({
    required this.id,
    required this.name,
    required this.quantityMilli,
    required this.unitPriceMinor,
    required this.discountMinor,
    required this.totalMinor,
    this.categoryId,
    this.notes,
  });

  final String id;
  final String name;
  final int quantityMilli;
  final int unitPriceMinor;
  final int discountMinor;
  final int totalMinor;
  final String? categoryId;
  final String? notes;
}

/// A recorded income, expense or transfer.
class LedgerTransaction {
  const LedgerTransaction({
    required this.id,
    required this.title,
    required this.type,
    required this.amount,
    required this.baseAmount,
    required this.exchangeRateMicro,
    required this.totalMode,
    required this.roundingAdjustmentMinor,
    required this.occurredOn,
    required this.accountId,
    this.categoryId,
    this.toAccountId,
    this.paymentMethod,
    this.notes,
    this.categoryName,
    this.categoryColor,
    this.categoryIconKey,
    this.accountName,
    this.toAccountName,
    this.itemCount = 0,
    this.items = const [],
  });

  final String id;
  final String title;
  final TxType type;

  /// In the account's currency.
  final Money amount;

  /// In the default currency; what reports and budgets use.
  final Money baseAmount;
  final int exchangeRateMicro;
  final TotalMode totalMode;
  final int roundingAdjustmentMinor;

  /// Local calendar date, time of day dropped.
  final DateTime occurredOn;
  final String? accountId;
  final String? categoryId;
  final String? toAccountId;
  final String? paymentMethod;
  final String? notes;

  final String? categoryName;
  final int? categoryColor;
  final String? categoryIconKey;
  final String? accountName;
  final String? toAccountName;

  /// Number of item lines; [items] is only filled when one transaction is
  /// loaded for editing.
  final int itemCount;
  final List<LedgerItem> items;
}
