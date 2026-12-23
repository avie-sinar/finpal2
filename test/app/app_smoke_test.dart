import 'package:finance_planner/app/app.dart';
import 'package:finance_planner/app/router/app_nav_bar.dart';
import 'package:finance_planner/app/startup_gate.dart';
import 'package:finance_planner/core/money/money.dart';
import 'package:finance_planner/core/theme/appearance_controller.dart';
import 'package:finance_planner/core/theme/appearance_settings.dart';
import 'package:finance_planner/features/account/data/account_controller.dart';
import 'package:finance_planner/features/accounts/data/account_repository.dart';
import 'package:finance_planner/features/accounts/domain/finance_account.dart';
import 'package:finance_planner/features/budgets/data/budget_repository.dart';
import 'package:finance_planner/features/categories/data/category_repository.dart';
import 'package:finance_planner/features/commitments/data/commitment_providers.dart';
import 'package:finance_planner/features/commitments/domain/commitment_models.dart';
import 'package:finance_planner/features/dashboard/data/dashboard_providers.dart';
import 'package:finance_planner/features/dashboard/domain/dashboard_models.dart';
import 'package:finance_planner/features/transactions/data/transaction_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/fake_google_auth.dart';

Future<ProviderContainer> _pumpApp(WidgetTester tester) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        // No Google plugin in tests: the account simply stays Guest.
        googleAuthProvider.overrideWithValue(FakeGoogleAuth()),
        // The database itself is covered by app_database_test.dart; opening
        // a real one inside FakeAsync would hang the widget test.
        databaseReadyProvider.overrideWith((ref) async {}),
        // Screens read these streams; fixed data keeps the widget test free
        // of real database I/O, which FakeAsync cannot drive.
        monthSummaryProvider.overrideWith(
          (ref) => Stream.value(
            const MonthSummary(income: Money.zero(), expense: Money.zero()),
          ),
        ),
        topExpenseCategoriesProvider.overrideWith(
          (ref) => Stream.value(const <CategorySpend>[]),
        ),
        recentTransactionsProvider.overrideWith(
          (ref) => Stream.value(const []),
        ),
        transactionListProvider.overrideWith((ref) => Stream.value(const [])),
        categoriesProvider.overrideWith((ref) => Stream.value(const [])),
        currentBudgetViewProvider.overrideWith(
          (ref) => const Stream<BudgetMonthView>.empty(),
        ),
        dueSoonProvider.overrideWith(
          (ref) => Stream.value(const <DueSoonItem>[]),
        ),
        accountsWithBalancesProvider.overrideWith(
          (ref) => Stream.value(const <AccountBalance>[]),
        ),
      ],
      child: const FinancePlannerApp(),
    ),
  );
  await tester.pumpAndSettle();
  return ProviderScope.containerOf(
    tester.element(find.byType(FinancePlannerApp)),
  );
}

void main() {
  testWidgets('starts on the dashboard with five navigation destinations', (
    tester,
  ) async {
    await _pumpApp(tester);
    expect(find.byType(AppNavBar), findsOneWidget);
    expect(find.byType(AppNavButton), findsNWidgets(5));
    expect(find.text('Dashboard'), findsWidgets);
  });

  testWidgets('the dashboard offers to add a first transaction', (
    tester,
  ) async {
    // Tall enough that the whole dashboard is built.
    tester.view.physicalSize = const Size(800, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await _pumpApp(tester);
    expect(find.text('Nothing recorded yet.'), findsOneWidget);
    expect(find.text('Add your first transaction'), findsOneWidget);
    expect(find.text('No spending recorded this month.'), findsOneWidget);
  });

  testWidgets('the transactions tab shows an empty state', (tester) async {
    await _pumpApp(tester);
    await tester.tap(find.text('Transactions'));
    await tester.pumpAndSettle();
    expect(find.text('No transactions in this period.'), findsOneWidget);
    expect(find.byIcon(Icons.search), findsOneWidget);
  });

  testWidgets('quick actions open from the add button', (tester) async {
    await _pumpApp(tester);
    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
    expect(find.text('Add transaction'), findsOneWidget);
    expect(find.text('Scan receipt'), findsOneWidget);
    expect(find.text('Add commitment'), findsOneWidget);
  });

  testWidgets('choosing dark mode in Appearance applies and persists it', (
    tester,
  ) async {
    // Tall enough that Settings is not hidden behind the navigation bar.
    tester.view.physicalSize = const Size(800, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final container = await _pumpApp(tester);

    await tester.tap(find.text('More'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Appearance'));
    await tester.pumpAndSettle();
    expect(find.text('Preview'), findsOneWidget);

    await tester.tap(find.text('Dark'));
    await tester.pumpAndSettle();
    // The hex TextField has its own horizontal Scrollable, so name the
    // page's vertical one explicitly (the first Scrollable in the tree).
    await tester.scrollUntilVisible(
      find.text('Apply'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();

    expect(container.read(appearanceProvider).mode, ThemeModeSetting.dark);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(appearancePrefsKey), contains('"mode":"dark"'));
  });
}
