import 'package:finance_planner/core/money/money.dart';

/// Income and spending for one month, in the default currency. Transfers are
/// excluded because they only move money between the user's own accounts.
class MonthSummary {
  const MonthSummary({required this.income, required this.expense});

  final Money income;
  final Money expense;

  Money get net => income - expense;
}

/// How much of a month's spending went to one category.
class CategorySpend {
  const CategorySpend({
    required this.name,
    required this.amount,
    required this.shareBasisPoints,
    this.categoryId,
    this.colorValue,
    this.iconKey,
  });

  /// Null for spending with no category.
  final String? categoryId;
  final String name;
  final int? colorValue;
  final String? iconKey;
  final Money amount;

  /// Share of the month's total spending, in basis points (100% = 10000).
  final int shareBasisPoints;
}
