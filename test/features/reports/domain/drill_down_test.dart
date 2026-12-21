import 'package:finance_planner/features/reports/domain/drill_down.dart';
import 'package:finance_planner/features/reports/domain/report_calculator.dart';
import 'package:finance_planner/features/reports/domain/report_models.dart';
import 'package:finance_planner/features/transactions/domain/ledger_transaction.dart';
import 'package:flutter_test/flutter_test.dart';

SpendingReport _report() {
  const parentOf = {'food': null, 'snacks': 'food', 'fuel': null};
  return SpendingReport(
    from: DateTime(2026, 12),
    toExclusive: DateTime(2027),
    currencyCode: 'MYR',
    totalMinor: 10000,
    slices: spendingSlices({'food': 6000, 'fuel': 3000, null: 1000}, parentOf),
    labels: const {
      'food': ReportCategoryLabel(name: 'Groceries'),
      'snacks': ReportCategoryLabel(name: 'Snacks'),
      'fuel': ReportCategoryLabel(name: 'Fuel'),
    },
    parentOf: parentOf,
  );
}

SpendSlice _slice(SpendingReport report, String? id) =>
    report.slices.firstWhere((s) => s.categoryId == id);

void main() {
  test('a category includes its subcategories', () {
    expect(
      categoryAndChildren('food', const {'snacks': 'food', 'fuel': null}),
      {'food', 'snacks'},
    );
    expect(categoryAndChildren('fuel', const {'snacks': 'food'}), {'fuel'});
  });

  test('a category slice opens that month\'s expenses in the category', () {
    final report = _report();
    final filter = drillDownFilter(_slice(report, 'food'), report)!;
    expect(filter.categoryIds, {'food', 'snacks'});
    expect(filter.uncategorisedOnly, isFalse);
    expect(filter.type, TxType.expense);
    expect(filter.from, DateTime(2026, 12));
    expect(filter.to, DateTime(2026, 12, 31));
    expect(filter.scopeLabel, 'Groceries');
  });

  test('the period ends on the last day of the month, also in January', () {
    final report = SpendingReport(
      from: DateTime(2027),
      toExclusive: DateTime(2027, 2),
      currencyCode: 'MYR',
      totalMinor: 100,
      slices: spendingSlices({'fuel': 100}, const {}),
      labels: const {'fuel': ReportCategoryLabel(name: 'Fuel')},
    );
    final filter = drillDownFilter(report.slices.single, report)!;
    expect(filter.to, DateTime(2027, 1, 31));
  });

  test('the uncategorised slice opens transactions without a category', () {
    final report = _report();
    final slice = report.slices.firstWhere(
      (s) => s.kind == SliceKind.uncategorised,
    );
    final filter = drillDownFilter(slice, report)!;
    expect(filter.uncategorisedOnly, isTrue);
    expect(filter.categoryIds, isEmpty);
    expect(filter.scopeLabel, 'uncategorised spending');
  });

  test('the Other slice has nothing to open', () {
    final report = _report();
    const other = SpendSlice(
      kind: SliceKind.other,
      totalMinor: 500,
      shareBasisPoints: 500,
    );
    expect(drillDownFilter(other, report), isNull);
  });
}
