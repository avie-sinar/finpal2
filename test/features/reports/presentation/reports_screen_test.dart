import 'dart:io';

import 'package:finance_planner/core/theme/app_theme.dart';
import 'package:finance_planner/core/theme/appearance_settings.dart';
import 'package:finance_planner/features/documents/data/document_exporter.dart';
import 'package:finance_planner/features/reports/data/report_exporter.dart';
import 'package:finance_planner/features/reports/data/report_repository.dart';
import 'package:finance_planner/features/reports/domain/report_calculator.dart';
import 'package:finance_planner/features/reports/domain/report_models.dart';
import 'package:finance_planner/features/reports/presentation/reports_screen.dart';
import 'package:finance_planner/features/transactions/data/transaction_providers.dart';
import 'package:finance_planner/features/transactions/domain/ledger_transaction.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

final ThemeData _theme = AppTheme.build(
  const AppearanceSettings(),
  Brightness.light,
);

final DateTime _december = DateTime(2026, 12);

class _December extends ReportMonthNotifier {
  @override
  DateTime build() => _december;
}

const _labels = {
  'food': ReportCategoryLabel(name: 'Groceries'),
  'fuel': ReportCategoryLabel(name: 'Fuel'),
};

const _parentOf = {'food': null, 'fuel': null, 'snacks': 'food'};

SpendingReport _spending({bool empty = false}) {
  final byCategory = empty ? <String?, int>{} : {'food': 7500, 'fuel': 2500};
  return SpendingReport(
    from: _december,
    toExclusive: DateTime(2027),
    currencyCode: 'MYR',
    totalMinor: empty ? 0 : 10000,
    slices: spendingSlices(byCategory, _parentOf),
    labels: _labels,
    parentOf: _parentOf,
  );
}

TrendReport _trend() => TrendReport(
  currencyCode: 'MYR',
  points: buildTrend(
    endMonth: _december,
    months: 6,
    incomeByMonth: const {'2026-12': 300000},
    expenseByMonth: const {'2026-12': 10000, '2026-11': 5000},
  ),
);

ComparisonReport _comparison({bool empty = false}) {
  final changes = empty
      ? <CategoryChange>[]
      : compareMonths(
          current: {'food': 7500, 'fuel': 2500},
          previous: {'food': 5000},
          parentOf: const {},
        );
  final totals = comparisonTotals(changes);
  return ComparisonReport(
    month: _december,
    previousMonth: DateTime(2026, 11),
    currencyCode: 'MYR',
    currentTotalMinor: totals.current,
    previousTotalMinor: totals.previous,
    changes: changes,
    labels: _labels,
  );
}

class _FakeExporter implements ReportExporter {
  final calls = <String>[];
  final cleaned = <File>[];
  int csvRows = 3;
  bool fail = false;

  @override
  Future<ExportedFile> exportSummaryPdf(DateTime month) async {
    calls.add('pdf ${month.year}-${month.month}');
    if (fail) throw StateError('disk full');
    return ExportedFile(file: File('/tmp/summary.pdf'));
  }

  @override
  Future<ExportedFile> exportTransactionsCsv({
    required DateTime from,
    required DateTime toExclusive,
  }) async {
    calls.add(
      'csv ${from.year}-${from.month} to '
      '${toExclusive.year}-${toExclusive.month}',
    );
    if (fail) throw StateError('disk full');
    return ExportedFile(file: File('/tmp/tx.csv'), rowCount: csvRows);
  }

  @override
  Future<void> cleanUp(List<File> files) async => cleaned.addAll(files);

  // The selection exports are not used by the reports screen.
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _FakeSharer implements FileSharer {
  final shared = <String>[];

  @override
  Future<void> shareFiles(List<File> files, {String? subject}) async {
    shared.addAll([for (final f in files) f.path]);
  }
}

Future<void> _pump(
  WidgetTester tester, {
  SpendingReport? spending,
  ComparisonReport? comparison,
  _FakeExporter? exporter,
  _FakeSharer? sharer,
  bool failing = false,
}) async {
  tester.view.physicalSize = const Size(800, 3200);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final overrides = <Override>[
    reportMonthProvider.overrideWith(_December.new),
    reportSpendingProvider.overrideWith(
      (ref) => failing
          ? Stream.error(StateError('x'))
          : Stream.value(spending ?? _spending()),
    ),
    reportTrendProvider.overrideWith((ref) => Stream.value(_trend())),
    reportComparisonProvider.overrideWith(
      (ref) => Stream.value(comparison ?? _comparison()),
    ),
    if (exporter != null) reportExporterProvider.overrideWithValue(exporter),
    if (sharer != null) fileSharerProvider.overrideWithValue(sharer),
  ];
  final router = GoRouter(
    routes: [
      GoRoute(path: '/', builder: (context, state) => const ReportsScreen()),
      GoRoute(
        path: '/transactions',
        builder: (context, state) => const Text('transactions screen'),
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: overrides,
      child: MaterialApp.router(theme: _theme, routerConfig: router),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('shows the month, totals and every report', (tester) async {
    await _pump(tester);
    expect(find.text('Dec 2026'), findsOneWidget);
    expect(find.text('Income'), findsWidgets);
    expect(find.text('Net'), findsOneWidget);
    expect(find.text('Spending by category'), findsOneWidget);
    expect(find.text('Last 6 months'), findsOneWidget);
    expect(find.text('Compared with Nov 2026'), findsOneWidget);
    expect(find.text('Export'), findsOneWidget);
  });

  testWidgets('lists each category with its share', (tester) async {
    await _pump(tester);
    expect(find.text('Groceries'), findsWidgets);
    expect(find.text('Fuel'), findsWidgets);
    expect(find.text('75.0%'), findsOneWidget);
    expect(find.text('25.0%'), findsOneWidget);
  });

  testWidgets('lists the months of the trend', (tester) async {
    await _pump(tester);
    for (final name in ['Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec']) {
      expect(find.text(name), findsWidgets);
    }
  });

  testWidgets('says how spending changed since last month', (tester) async {
    await _pump(tester);
    expect(find.text('Total MYR 100.00, was MYR 50.00'), findsOneWidget);
    expect(find.text('Up MYR 25.00 (+50.0%)'), findsOneWidget);
    // Nothing was spent on fuel the month before: no percentage.
    expect(find.text('Up MYR 25.00'), findsOneWidget);
  });

  testWidgets('empty months say so', (tester) async {
    await _pump(
      tester,
      spending: _spending(empty: true),
      comparison: _comparison(empty: true),
    );
    expect(find.text('No spending recorded this month.'), findsOneWidget);
    expect(find.text('No spending in either month.'), findsOneWidget);
  });

  testWidgets('a report that fails to load says so', (tester) async {
    await _pump(tester, failing: true);
    expect(find.text('This report could not be loaded.'), findsOneWidget);
    // The other reports still show.
    expect(find.text('Compared with Nov 2026'), findsOneWidget);
  });

  testWidgets('previous month moves the switcher back', (tester) async {
    await _pump(tester);
    await tester.tap(find.byTooltip('Previous month'));
    await tester.pumpAndSettle();
    expect(find.text('Nov 2026'), findsOneWidget);
  });

  group('drill-down', () {
    testWidgets('a category opens its transactions for the month', (
      tester,
    ) async {
      await _pump(tester);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(ReportsScreen)),
      );
      // The legend row, not the comparison line below it.
      await tester.tap(find.text('Groceries').first);
      await tester.pumpAndSettle();
      expect(find.text('transactions screen'), findsOneWidget);
      final filter = container.read(transactionFilterProvider);
      expect(filter.categoryIds, {'food', 'snacks'});
      expect(filter.scopeLabel, 'Groceries');
      expect(filter.type, TxType.expense);
      expect(filter.from, DateTime(2026, 12));
      expect(filter.to, DateTime(2026, 12, 31));
    });

    testWidgets('the Other row is not tappable', (tester) async {
      // Eight categories: six slices shown, the rest folded into Other.
      final byCategory = {for (var i = 0; i < 8; i++) 'c$i': 1000 - i * 10};
      final report = SpendingReport(
        from: _december,
        toExclusive: DateTime(2027),
        currencyCode: 'MYR',
        totalMinor: byCategory.values.fold(0, (a, b) => a + b),
        slices: spendingSlices(byCategory, const {}),
        labels: {
          for (final id in byCategory.keys)
            id: ReportCategoryLabel(name: 'Category $id'),
        },
      );
      await _pump(tester, spending: report);
      await tester.tap(find.text('Other'));
      await tester.pumpAndSettle();
      expect(find.text('transactions screen'), findsNothing);
      expect(find.byType(ReportsScreen), findsOneWidget);
    });
  });

  group('export', () {
    testWidgets('the PDF is built for the month, shared, then removed', (
      tester,
    ) async {
      final exporter = _FakeExporter();
      final sharer = _FakeSharer();
      await _pump(tester, exporter: exporter, sharer: sharer);
      await tester.tap(find.text('Summary for Dec 2026 (PDF)'));
      await tester.pumpAndSettle();
      expect(exporter.calls, ['pdf 2026-12']);
      expect(sharer.shared, ['/tmp/summary.pdf']);
      expect(exporter.cleaned.map((f) => f.path), ['/tmp/summary.pdf']);
    });

    testWidgets('the month CSV covers exactly that month', (tester) async {
      final exporter = _FakeExporter();
      final sharer = _FakeSharer();
      await _pump(tester, exporter: exporter, sharer: sharer);
      await tester.tap(find.text('Transactions for Dec 2026 (CSV)'));
      await tester.pumpAndSettle();
      expect(exporter.calls, ['csv 2026-12 to 2027-1']);
      expect(sharer.shared, ['/tmp/tx.csv']);
    });

    testWidgets('the year CSV covers the whole year', (tester) async {
      final exporter = _FakeExporter();
      await _pump(tester, exporter: exporter, sharer: _FakeSharer());
      await tester.tap(find.text('Transactions for 2026 (CSV)'));
      await tester.pumpAndSettle();
      expect(exporter.calls, ['csv 2026-1 to 2027-1']);
    });

    testWidgets('a CSV with no transactions is not shared', (tester) async {
      final exporter = _FakeExporter()..csvRows = 0;
      final sharer = _FakeSharer();
      await _pump(tester, exporter: exporter, sharer: sharer);
      await tester.tap(find.text('Transactions for Dec 2026 (CSV)'));
      await tester.pumpAndSettle();
      expect(sharer.shared, isEmpty);
      expect(
        find.text('There are no transactions in that period.'),
        findsOneWidget,
      );
      expect(exporter.cleaned, isNotEmpty);
    });

    testWidgets('a failure shows a message and shares nothing', (tester) async {
      final exporter = _FakeExporter()..fail = true;
      final sharer = _FakeSharer();
      await _pump(tester, exporter: exporter, sharer: sharer);
      await tester.tap(find.text('Summary for Dec 2026 (PDF)'));
      await tester.pumpAndSettle();
      expect(find.text('The file could not be created.'), findsOneWidget);
      expect(sharer.shared, isEmpty);
    });
  });
}
