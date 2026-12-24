/// Pure report arithmetic. Amounts are integer minor units of the default
/// currency (the stored base amount); only income and expense are reported,
/// never transfers. Nothing here touches the database.
library;

import 'package:finance_planner/core/dates/local_date.dart';

/// What a spending slice stands for.
enum SliceKind { category, uncategorised, other }

/// One slice of the spending breakdown.
class SpendSlice {
  const SpendSlice({
    required this.kind,
    required this.totalMinor,
    required this.shareBasisPoints,
    this.categoryId,
  });

  final SliceKind kind;

  /// Set only for [SliceKind.category].
  final String? categoryId;
  final int totalMinor;

  /// Share of all spending in basis points (10000 = 100%), rounded down.
  final int shareBasisPoints;
}

/// The category a spending row is reported under: a subcategory is reported
/// under its parent, and anything unknown stays as it is.
String? reportCategory(String? categoryId, Map<String, String?> parentOf) {
  if (categoryId == null) return null;
  return parentOf[categoryId] ?? categoryId;
}

/// Totals by reported category, subcategories rolled into their parents.
/// The key null is uncategorised spending.
Map<String?, int> rollUp(
  Map<String?, int> byCategory,
  Map<String, String?> parentOf,
) {
  final result = <String?, int>{};
  for (final entry in byCategory.entries) {
    final key = reportCategory(entry.key, parentOf);
    result[key] = (result[key] ?? 0) + entry.value;
  }
  return result;
}

/// The spending breakdown: the [maxSlices] biggest categories, largest first,
/// with the rest folded into one "other" slice. Uncategorised spending is its
/// own slice and competes like a category. Zero totals are left out.
List<SpendSlice> spendingSlices(
  Map<String?, int> byCategory,
  Map<String, String?> parentOf, {
  int maxSlices = 6,
}) {
  final rolled = rollUp(byCategory, parentOf)
    ..removeWhere((_, total) => total <= 0);
  final grand = rolled.values.fold<int>(0, (a, b) => a + b);
  int share(int total) => grand == 0 ? 0 : total * 10000 ~/ grand;

  final ordered = rolled.entries.toList()
    ..sort((a, b) {
      final byTotal = b.value.compareTo(a.value);
      return byTotal != 0 ? byTotal : (a.key ?? '').compareTo(b.key ?? '');
    });

  SpendSlice slice(MapEntry<String?, int> e) => SpendSlice(
    kind: e.key == null ? SliceKind.uncategorised : SliceKind.category,
    categoryId: e.key,
    totalMinor: e.value,
    shareBasisPoints: share(e.value),
  );

  if (ordered.length <= maxSlices) return [for (final e in ordered) slice(e)];
  final shown = ordered.take(maxSlices - 1).toList();
  final restTotal = ordered
      .skip(maxSlices - 1)
      .fold<int>(0, (sum, e) => sum + e.value);
  return [
    for (final e in shown) slice(e),
    SpendSlice(
      kind: SliceKind.other,
      totalMinor: restTotal,
      shareBasisPoints: share(restTotal),
    ),
  ];
}

/// Income and expense of one month.
class MonthTotals {
  const MonthTotals({
    required this.month,
    required this.incomeMinor,
    required this.expenseMinor,
  });

  final DateTime month;
  final int incomeMinor;
  final int expenseMinor;

  /// Income minus expense; negative when more was spent than earned.
  int get netMinor => incomeMinor - expenseMinor;
}

/// [months] months ending at [endMonth] (inclusive), oldest first. A month
/// with no data is present with zero totals, so charts have no gaps.
/// The maps are keyed by `YYYY-MM`.
List<MonthTotals> buildTrend({
  required DateTime endMonth,
  required int months,
  required Map<String, int> incomeByMonth,
  required Map<String, int> expenseByMonth,
}) {
  final end = firstOfMonth(endMonth);
  return [
    for (var i = months - 1; i >= 0; i--)
      () {
        final month = DateTime(end.year, end.month - i);
        final key = monthKey(month);
        return MonthTotals(
          month: month,
          incomeMinor: incomeByMonth[key] ?? 0,
          expenseMinor: expenseByMonth[key] ?? 0,
        );
      }(),
  ];
}

/// One category's spending in two months.
class CategoryChange {
  const CategoryChange({
    required this.categoryId,
    required this.currentMinor,
    required this.previousMinor,
  });

  /// Null is uncategorised spending.
  final String? categoryId;
  final int currentMinor;
  final int previousMinor;

  /// Positive means more was spent than before.
  int get changeMinor => currentMinor - previousMinor;

  /// Change as basis points of the previous month; null when there was no
  /// spending before, where a percentage has no meaning.
  int? get changeBasisPoints =>
      previousMinor == 0 ? null : changeMinor * 10000 ~/ previousMinor;
}

/// Compares spending in two months by reported category, biggest change
/// first (by size, up or down). Categories with no spending in either month
/// are left out.
List<CategoryChange> compareMonths({
  required Map<String?, int> current,
  required Map<String?, int> previous,
  required Map<String, String?> parentOf,
}) {
  final now = rollUp(current, parentOf);
  final before = rollUp(previous, parentOf);
  final keys = {...now.keys, ...before.keys};
  final changes =
      [
          for (final key in keys)
            CategoryChange(
              categoryId: key,
              currentMinor: now[key] ?? 0,
              previousMinor: before[key] ?? 0,
            ),
        ].where((c) => c.currentMinor != 0 || c.previousMinor != 0).toList()
        ..sort((a, b) {
          final bySize = b.changeMinor.abs().compareTo(a.changeMinor.abs());
          return bySize != 0
              ? bySize
              : (a.categoryId ?? '').compareTo(b.categoryId ?? '');
        });
  return changes;
}

/// Totals across a whole comparison.
({int current, int previous}) comparisonTotals(List<CategoryChange> changes) =>
    (
      current: changes.fold<int>(0, (s, c) => s + c.currentMinor),
      previous: changes.fold<int>(0, (s, c) => s + c.previousMinor),
    );
