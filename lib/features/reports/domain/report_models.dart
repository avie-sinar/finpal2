import 'package:finance_planner/features/reports/domain/report_calculator.dart';

/// How the UI and the PDF draw a category.
class ReportCategoryLabel {
  const ReportCategoryLabel({required this.name, this.colorValue});

  final String name;
  final int? colorValue;
}

/// Spending by category over a date range. Amounts are in the default
/// currency.
class SpendingReport {
  const SpendingReport({
    required this.from,
    required this.toExclusive,
    required this.currencyCode,
    required this.totalMinor,
    required this.slices,
    required this.labels,
    this.parentOf = const {},
  });

  final DateTime from;
  final DateTime toExclusive;
  final String currencyCode;
  final int totalMinor;
  final List<SpendSlice> slices;
  final Map<String, ReportCategoryLabel> labels;

  /// Each category's parent, so a drill-down can include subcategories.
  final Map<String, String?> parentOf;
}

/// Income and expense for consecutive months, oldest first.
class TrendReport {
  const TrendReport({required this.currencyCode, required this.points});

  final String currencyCode;
  final List<MonthTotals> points;
}

/// One month's spending against the month before.
class ComparisonReport {
  const ComparisonReport({
    required this.month,
    required this.previousMonth,
    required this.currencyCode,
    required this.currentTotalMinor,
    required this.previousTotalMinor,
    required this.changes,
    required this.labels,
  });

  final DateTime month;
  final DateTime previousMonth;
  final String currencyCode;
  final int currentTotalMinor;
  final int previousTotalMinor;
  final List<CategoryChange> changes;
  final Map<String, ReportCategoryLabel> labels;
}

/// Everything the PDF summary shows.
class SummaryReport {
  const SummaryReport({
    required this.month,
    required this.currencyCode,
    required this.totals,
    required this.spending,
    required this.trend,
    required this.comparison,
  });

  final DateTime month;
  final String currencyCode;
  final MonthTotals totals;
  final SpendingReport spending;
  final TrendReport trend;
  final ComparisonReport comparison;
}
