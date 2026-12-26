import 'package:finance_planner/core/theme/app_theme.dart';
import 'package:finance_planner/core/theme/appearance_settings.dart';
import 'package:finance_planner/features/planner/data/plan_repository.dart';
import 'package:finance_planner/features/planner/domain/plan_calculator.dart';
import 'package:finance_planner/features/planner/presentation/planner_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

final ThemeData _theme = AppTheme.build(
  const AppearanceSettings(),
  Brightness.light,
);

PlanMonthView _view({
  PlanFigures figures = const PlanFigures(),
  List<PlannedCommitment> commitments = const [],
  int actualIncome = 0,
  int actualSpent = 0,
  int paid = 0,
}) {
  final summary = summarisePlan(figures: figures, commitments: commitments);
  return PlanMonthView(
    month: DateTime(2026, 12),
    currencyCode: 'MYR',
    figures: figures,
    commitments: commitments,
    summary: summary,
    actualIncomeMinor: actualIncome,
    actualSpentMinor: actualSpent,
    paidCommitmentsMinor: paid,
    comparison: comparePlan(
      summary: summary,
      paidCommitmentsMinor: paid,
      actualIncomeMinor: actualIncome,
      actualSpentMinor: actualSpent,
    ),
  );
}

Future<void> _pump(WidgetTester tester, PlanMonthView view) async {
  tester.view.physicalSize = const Size(800, 3200);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        planMonthViewProvider.overrideWith((ref) => Stream.value(view)),
      ],
      child: MaterialApp(theme: _theme, home: const PlannerScreen()),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('an empty month offers to copy the last plan', (tester) async {
    await _pump(tester, _view());
    expect(find.text('Left to spend'), findsOneWidget);
    expect(find.text("Copy last month's plan"), findsOneWidget);
    expect(find.text('Nothing left to pay this month.'), findsOneWidget);
    expect(find.text('Add planned expense'), findsOneWidget);
  });

  testWidgets('shows the plan, commitments and items', (tester) async {
    await _pump(
      tester,
      _view(
        figures: const PlanFigures(
          salaryMinor: 500000,
          items: [PlannedItem(id: 'i1', name: 'Groceries', amountMinor: 80000)],
        ),
        commitments: [
          PlannedCommitment(
            commitmentId: 'c1',
            name: 'Rent',
            dueDate: DateTime(2026, 12, 25),
            outstandingMinor: 120000,
            inDefaultCurrency: true,
          ),
        ],
      ),
    );
    expect(find.text('Left to spend'), findsOneWidget);
    expect(find.text('Rent'), findsOneWidget);
    expect(find.text('25 Dec 2026'), findsOneWidget);
    expect(find.text('Groceries'), findsOneWidget);
    expect(find.text("Copy last month's plan"), findsNothing);
  });

  testWidgets('a plan above income is labelled over planned', (tester) async {
    await _pump(
      tester,
      _view(
        figures: const PlanFigures(
          salaryMinor: 100000,
          items: [PlannedItem(id: 'i1', name: 'Trip', amountMinor: 150000)],
        ),
      ),
    );
    expect(find.text('Over planned by'), findsOneWidget);
  });

  testWidgets('a commitment in another currency says it is not counted', (
    tester,
  ) async {
    await _pump(
      tester,
      _view(
        commitments: [
          PlannedCommitment(
            commitmentId: 'c1',
            name: 'Hosting',
            dueDate: DateTime(2026, 12, 5),
            outstandingMinor: 9900,
            inDefaultCurrency: false,
          ),
        ],
      ),
    );
    expect(find.textContaining('not counted'), findsWidgets);
  });

  testWidgets('compares the plan with what happened', (tester) async {
    await _pump(
      tester,
      _view(
        figures: const PlanFigures(
          salaryMinor: 500000,
          items: [PlannedItem(id: 'i1', name: 'Food', amountMinor: 100000)],
        ),
        actualIncome: 520000,
        actualSpent: 60000,
      ),
    );
    expect(find.text('Plan against what happened'), findsOneWidget);
    expect(find.textContaining('Spending is under plan by'), findsOneWidget);
    expect(find.textContaining('Income is above plan by'), findsOneWidget);
  });

  testWidgets('tapping the figures opens the editor', (tester) async {
    await _pump(tester, _view(figures: const PlanFigures(salaryMinor: 500000)));
    await tester.tap(find.text('Income and targets'));
    await tester.pumpAndSettle();
    expect(find.text('Salary (MYR)'), findsOneWidget);
    expect(find.widgetWithText(TextField, '5000.00'), findsOneWidget);
  });

  testWidgets('the Outlook tab shows the months, a total and opens one', (
    tester,
  ) async {
    PlanOutlookRow row(DateTime month, int salary, int target) =>
        PlanOutlookRow(
          month: month,
          summary: summarisePlan(
            figures: PlanFigures(
              salaryMinor: salary,
              savingsTargetMinor: target,
            ),
            commitments: const [],
          ),
        );
    final outlook = PlanOutlook(
      currencyCode: 'MYR',
      rows: [
        row(DateTime(2026, 12), 500000, 0),
        row(DateTime(2027, 1), 100000, 150000),
      ],
    );
    tester.view.physicalSize = const Size(800, 3200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          planMonthViewProvider.overrideWith((ref) => Stream.value(_view())),
          planOutlookProvider.overrideWith((ref) => Stream.value(outlook)),
        ],
        child: MaterialApp(theme: _theme, home: const PlannerScreen()),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Outlook'));
    await tester.pumpAndSettle();
    expect(find.text('Dec 26'), findsOneWidget);
    expect(find.text('Jan 27'), findsOneWidget);
    expect(find.text('Total'), findsOneWidget);
    expect(find.text('5,000.00'), findsWidgets);
    expect(find.text('-500.00'), findsWidgets);

    await tester.tap(find.text('Jan 27'));
    await tester.pumpAndSettle();
    expect(find.text('Left to spend'), findsOneWidget);
  });
}
