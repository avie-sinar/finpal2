import 'package:finance_planner/core/theme/app_theme.dart';
import 'package:finance_planner/core/theme/appearance_settings.dart';
import 'package:finance_planner/features/budgets/data/budget_repository.dart';
import 'package:finance_planner/features/budgets/domain/budget_calculator.dart';
import 'package:finance_planner/features/budgets/presentation/budgets_screen.dart';
import 'package:finance_planner/features/categories/data/category_repository.dart';
import 'package:finance_planner/features/categories/domain/category.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

final ThemeData _theme =
    AppTheme.build(const AppearanceSettings(), Brightness.light);

BudgetMonthView _view({
  Map<String, int> recurring = const {},
  Map<String, int> overrides = const {},
  Map<String, int> spent = const {},
  int uncategorised = 0,
}) =>
    BudgetMonthView(
      month: DateTime(2026, 12),
      currencyCode: 'MYR',
      data: buildBudgetMonth(
        recurring: recurring,
        overrides: overrides,
        spentByCategory: spent,
        parentOf: const {},
        uncategorisedMinor: uncategorised,
      ),
      labels: const {
        'food': BudgetCategoryLabel(name: 'Groceries'),
        'fuel': BudgetCategoryLabel(name: 'Fuel'),
      },
      recurring: recurring,
      overrides: overrides,
    );

Future<void> _pump(WidgetTester tester, BudgetMonthView view) async {
  tester.view.physicalSize = const Size(800, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final overrides = <Override>[
    budgetMonthViewProvider.overrideWith((ref) => Stream.value(view)),
    // The editor reads the category list; never open a real database here.
    categoriesProvider.overrideWith(
      (ref) => Stream.value(const <FinanceCategory>[]),
    ),
  ];
  await tester.pumpWidget(
    ProviderScope(
      overrides: overrides,
      child: MaterialApp(theme: _theme, home: const BudgetsScreen()),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  group('budgetProgress', () {
    BudgetLine line(int limit, int spent) => BudgetLine(
          categoryId: 'c',
          limitMinor: limit,
          spentMinor: spent,
          isOverride: false,
        );

    test('is the used share, capped at full', () {
      expect(budgetProgress(line(10000, 2500)), 0.25);
      expect(budgetProgress(line(10000, 20000)), 1);
      expect(budgetProgress(line(10000, 0)), 0);
    });

    test('a zero limit is full only when something was spent', () {
      expect(budgetProgress(line(0, 0)), 0);
      expect(budgetProgress(line(0, 5)), 1);
    });
  });

  testWidgets('explains an empty month', (tester) async {
    await _pump(tester, _view());
    expect(find.textContaining('No budgets yet'), findsOneWidget);
    expect(find.text('Add budget'), findsOneWidget);
  });

  testWidgets('shows lines with status and the summary', (tester) async {
    await _pump(
      tester,
      _view(
        recurring: {'food': 50000, 'fuel': 10000},
        spent: {'food': 45000, 'fuel': 12000},
        uncategorised: 3000,
      ),
    );
    expect(find.text('Groceries'), findsOneWidget);
    expect(find.text('Fuel'), findsOneWidget);
    expect(find.textContaining('Over budget'), findsWidgets);
    expect(find.textContaining('Near the limit'), findsOneWidget);
    expect(find.text('Not in any budget'), findsOneWidget);
    expect(find.text('Budgeted'), findsOneWidget);
  });

  testWidgets('marks a limit that only applies to this month', (tester) async {
    await _pump(
      tester,
      _view(recurring: {'food': 50000}, overrides: {'food': 60000}),
    );
    expect(find.text('This month only'), findsOneWidget);
  });

  testWidgets('tapping a line opens the editor with its amount', (
    tester,
  ) async {
    await _pump(tester, _view(recurring: {'food': 50000}));
    await tester.tap(find.text('Groceries'));
    await tester.pumpAndSettle();
    expect(find.text('Every month'), findsOneWidget);
    expect(find.text('Remove budget'), findsOneWidget);
    expect(find.widgetWithText(TextField, '500.00'), findsOneWidget);
  });

  testWidgets('the editor offers the usual limit when a month has its own', (
    tester,
  ) async {
    await _pump(
      tester,
      _view(recurring: {'food': 50000}, overrides: {'food': 60000}),
    );
    await tester.tap(find.text('Groceries'));
    await tester.pumpAndSettle();
    expect(find.text('Use the usual limit'), findsOneWidget);
    expect(find.widgetWithText(TextField, '600.00'), findsOneWidget);
  });
}
