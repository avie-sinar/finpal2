import 'package:drift/drift.dart';
import 'package:finance_planner/core/database/app_database.dart';
import 'package:finance_planner/core/database/database_provider.dart';
import 'package:finance_planner/core/dates/local_date.dart';
import 'package:finance_planner/features/foundation/data/profile_repository.dart';
import 'package:finance_planner/features/reports/domain/csv_export.dart';
import 'package:finance_planner/features/reports/domain/report_calculator.dart';
import 'package:finance_planner/features/reports/domain/report_models.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Reads the numbers behind the reports.
///
/// Rules (ADR 0006): only income and expense are reported, never transfers;
/// every amount is the stored amount in the default currency
/// (`base_amount_minor`); deleted transactions are ignored.
class ReportRepository {
  ReportRepository(this._db, this._profiles);

  final AppDatabase _db;
  final ProfileRepository _profiles;

  /// Re-runs [load] whenever transactions or categories change.
  Stream<T> _watching<T>(Future<T> Function() load) => _db
      .customSelect(
        'SELECT 1 AS report_data',
        readsFrom: {_db.transactions, _db.categories},
      )
      .watch()
      .asyncMap((_) => load());

  /// Spending in [month], kept up to date.
  Stream<SpendingReport> watchSpending(DateTime month) {
    final first = firstOfMonth(month);
    return _watching(
      () => spending(from: first, toExclusive: firstOfNextMonth(first)),
    );
  }

  /// The trend ending at [endMonth], kept up to date.
  Stream<TrendReport> watchTrend(DateTime endMonth, {int months = 6}) =>
      _watching(() => trend(endMonth: endMonth, months: months));

  /// [month] against the month before, kept up to date.
  Stream<ComparisonReport> watchComparison(DateTime month) =>
      _watching(() => comparison(month));

  /// Spending by category in `[from, toExclusive)`.
  Future<SpendingReport> spending({
    required DateTime from,
    required DateTime toExclusive,
  }) async {
    final currency = await _profiles.defaultCurrency();
    final byCategory = await _expenseByCategory(from, toExclusive);
    final categories = await _categories();
    return SpendingReport(
      from: dateOnly(from),
      toExclusive: dateOnly(toExclusive),
      currencyCode: currency,
      totalMinor: byCategory.values.fold<int>(0, (a, b) => a + b),
      slices: spendingSlices(byCategory, categories.parentOf),
      labels: categories.labels,
      parentOf: categories.parentOf,
    );
  }

  /// Income and expense for the [months] months ending at [endMonth].
  Future<TrendReport> trend({
    required DateTime endMonth,
    int months = 6,
  }) async {
    final currency = await _profiles.defaultCurrency();
    final end = firstOfMonth(endMonth);
    final start = DateTime(end.year, end.month - (months - 1));
    final rows = await _db
        .customSelect(
          'SELECT substr(occurred_on, 1, 7) AS month, tx_type, '
          'SUM(base_amount_minor) AS total FROM transactions '
          "WHERE deleted_at IS NULL AND tx_type IN ('income', 'expense') "
          'AND occurred_on >= ? AND occurred_on < ? GROUP BY month, tx_type',
          variables: [
            Variable.withString(formatIsoDate(start)),
            Variable.withString(formatIsoDate(firstOfNextMonth(end))),
          ],
        )
        .get();
    final income = <String, int>{};
    final expense = <String, int>{};
    for (final row in rows) {
      final target = row.read<String>('tx_type') == 'income' ? income : expense;
      target[row.read<String>('month')] = row.read<int>('total');
    }
    return TrendReport(
      currencyCode: currency,
      points: buildTrend(
        endMonth: end,
        months: months,
        incomeByMonth: income,
        expenseByMonth: expense,
      ),
    );
  }

  /// Spending in [month] against the month before it.
  Future<ComparisonReport> comparison(DateTime month) async {
    final currency = await _profiles.defaultCurrency();
    final current = firstOfMonth(month);
    final previous = DateTime(current.year, current.month - 1);
    final now = await _expenseByCategory(current, firstOfNextMonth(current));
    final before = await _expenseByCategory(
      previous,
      firstOfNextMonth(previous),
    );
    final categories = await _categories();
    final changes = compareMonths(
      current: now,
      previous: before,
      parentOf: categories.parentOf,
    );
    final totals = comparisonTotals(changes);
    return ComparisonReport(
      month: current,
      previousMonth: previous,
      currencyCode: currency,
      currentTotalMinor: totals.current,
      previousTotalMinor: totals.previous,
      changes: changes,
      labels: categories.labels,
    );
  }

  /// The data for the PDF summary of [month].
  Future<SummaryReport> summary(DateTime month, {int trendMonths = 6}) async {
    final first = firstOfMonth(month);
    final spending = await this.spending(
      from: first,
      toExclusive: firstOfNextMonth(first),
    );
    final trend = await this.trend(endMonth: first, months: trendMonths);
    final comparison = await this.comparison(first);
    return SummaryReport(
      month: first,
      currencyCode: spending.currencyCode,
      totals: trend.points.last,
      spending: spending,
      trend: trend,
      comparison: comparison,
    );
  }

  /// Every transaction in `[from, toExclusive)` for the CSV, oldest first.
  /// Unlike the reports this includes transfers: a file of your own records
  /// should not silently leave some out.
  Future<List<CsvTransactionRow>> exportRows({
    required DateTime from,
    required DateTime toExclusive,
  }) async {
    final currency = await _profiles.defaultCurrency();
    final rows = await _db
        .customSelect(
          'SELECT t.occurred_on, t.title, t.tx_type, t.amount_minor, '
          't.currency_code, t.base_amount_minor, t.notes, '
          'c.name AS category_name, p.name AS parent_name, '
          'a.name AS account_name, ta.name AS to_account_name '
          'FROM transactions t '
          'LEFT JOIN categories c ON c.id = t.category_id '
          'LEFT JOIN categories p ON p.id = c.parent_id '
          'LEFT JOIN accounts a ON a.id = t.account_id '
          'LEFT JOIN accounts ta ON ta.id = t.to_account_id '
          'WHERE t.deleted_at IS NULL AND t.occurred_on >= ? AND t.occurred_on < ? '
          'ORDER BY t.occurred_on, t.created_at, t.id',
          variables: [
            Variable.withString(formatIsoDate(from)),
            Variable.withString(formatIsoDate(toExclusive)),
          ],
        )
        .get();
    return _csvRows(rows, currency);
  }

  /// The given transactions (by id) for the CSV, oldest first. Ids that no
  /// longer exist are left out.
  Future<List<CsvTransactionRow>> exportRowsForIds(List<String> ids) async {
    final currency = await _profiles.defaultCurrency();
    final found = <QueryRow>[];
    // SQLite limits how many values one query may carry.
    for (var i = 0; i < ids.length; i += 400) {
      final chunk = ids.sublist(i, i + 400 > ids.length ? ids.length : i + 400);
      final marks = List.filled(chunk.length, '?').join(',');
      found.addAll(
        await _db
            .customSelect(
              'SELECT t.occurred_on, t.created_at, t.id, t.title, t.tx_type, '
              't.amount_minor, t.currency_code, t.base_amount_minor, t.notes, '
              'c.name AS category_name, p.name AS parent_name, '
              'a.name AS account_name, ta.name AS to_account_name '
              'FROM transactions t '
              'LEFT JOIN categories c ON c.id = t.category_id '
              'LEFT JOIN categories p ON p.id = c.parent_id '
              'LEFT JOIN accounts a ON a.id = t.account_id '
              'LEFT JOIN accounts ta ON ta.id = t.to_account_id '
              'WHERE t.deleted_at IS NULL AND t.id IN ($marks)',
              variables: [for (final id in chunk) Variable.withString(id)],
            )
            .get(),
      );
    }
    found.sort((x, y) {
      final byDate = x
          .read<String>('occurred_on')
          .compareTo(y.read<String>('occurred_on'));
      if (byDate != 0) return byDate;
      final byCreated = x
          .read<int>('created_at')
          .compareTo(y.read<int>('created_at'));
      return byCreated != 0
          ? byCreated
          : x.read<String>('id').compareTo(y.read<String>('id'));
    });
    return _csvRows(found, currency);
  }

  List<CsvTransactionRow> _csvRows(List<QueryRow> rows, String currency) {
    return [
      for (final row in rows)
        CsvTransactionRow(
          date: row.read<String>('occurred_on'),
          title: row.read<String>('title'),
          type: row.read<String>('tx_type'),
          category: _categoryText(
            row.readNullable<String>('category_name'),
            row.readNullable<String>('parent_name'),
          ),
          account: row.readNullable<String>('account_name'),
          toAccount: row.readNullable<String>('to_account_name'),
          amountMinor: row.read<int>('amount_minor'),
          currencyCode: row.read<String>('currency_code'),
          baseAmountMinor: row.read<int>('base_amount_minor'),
          baseCurrencyCode: currency,
          notes: row.readNullable<String>('notes'),
        ),
    ];
  }

  /// `Parent / Child` for a subcategory, so the file reads on its own.
  static String? _categoryText(String? name, String? parent) {
    if (name == null) return null;
    return parent == null ? name : '$parent / $name';
  }

  Future<Map<String?, int>> _expenseByCategory(
    DateTime from,
    DateTime toExclusive,
  ) async {
    final rows = await _db
        .customSelect(
          'SELECT category_id, SUM(base_amount_minor) AS total '
          'FROM transactions '
          "WHERE deleted_at IS NULL AND tx_type = 'expense' "
          'AND occurred_on >= ? AND occurred_on < ? GROUP BY category_id',
          variables: [
            Variable.withString(formatIsoDate(from)),
            Variable.withString(formatIsoDate(toExclusive)),
          ],
        )
        .get();
    return {
      for (final row in rows)
        row.readNullable<String>('category_id'): row.read<int>('total'),
    };
  }

  /// All categories, deleted ones included: old transactions keep pointing
  /// at them and their names still belong on a report.
  Future<
    ({Map<String, String?> parentOf, Map<String, ReportCategoryLabel> labels})
  >
  _categories() async {
    final rows = await _db
        .customSelect('SELECT id, name, parent_id, color_value FROM categories')
        .get();
    final parentOf = <String, String?>{};
    final labels = <String, ReportCategoryLabel>{};
    for (final row in rows) {
      final id = row.read<String>('id');
      parentOf[id] = row.readNullable<String>('parent_id');
      labels[id] = ReportCategoryLabel(
        name: row.read<String>('name'),
        colorValue: row.readNullable<int>('color_value'),
      );
    }
    return (parentOf: parentOf, labels: labels);
  }
}

/// The month the reports show; defaults to the current month.
class ReportMonthNotifier extends Notifier<DateTime> {
  @override
  DateTime build() => firstOfMonth(DateTime.now());

  void previous() => state = DateTime(state.year, state.month - 1);

  void next() => state = DateTime(state.year, state.month + 1);
}

final reportMonthProvider = NotifierProvider<ReportMonthNotifier, DateTime>(
  ReportMonthNotifier.new,
);

final reportSpendingProvider = StreamProvider<SpendingReport>((ref) {
  final month = ref.watch(reportMonthProvider);
  return ref.watch(reportRepositoryProvider).watchSpending(month);
});

final reportTrendProvider = StreamProvider<TrendReport>((ref) {
  final month = ref.watch(reportMonthProvider);
  return ref.watch(reportRepositoryProvider).watchTrend(month);
});

final reportComparisonProvider = StreamProvider<ComparisonReport>((ref) {
  final month = ref.watch(reportMonthProvider);
  return ref.watch(reportRepositoryProvider).watchComparison(month);
});

final reportRepositoryProvider = Provider<ReportRepository>(
  (ref) => ReportRepository(
    ref.watch(appDatabaseProvider),
    ref.watch(profileRepositoryProvider),
  ),
);
