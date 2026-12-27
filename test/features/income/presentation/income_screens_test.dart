import 'package:finance_planner/core/dates/local_date.dart';
import 'package:finance_planner/core/theme/app_theme.dart';
import 'package:finance_planner/core/theme/appearance_settings.dart';
import 'package:finance_planner/core/widgets/picker_field.dart';
import 'package:finance_planner/features/accounts/data/account_repository.dart';
import 'package:finance_planner/features/accounts/domain/finance_account.dart';
import 'package:finance_planner/features/categories/data/category_repository.dart';
import 'package:finance_planner/features/categories/domain/category.dart';
import 'package:finance_planner/features/commitments/domain/recurrence.dart';
import 'package:finance_planner/features/foundation/data/profile_repository.dart';
import 'package:finance_planner/features/income/data/income_repository.dart';
import 'package:finance_planner/features/income/domain/income_models.dart';
import 'package:finance_planner/features/income/presentation/income_detail_screen.dart';
import 'package:finance_planner/features/income/presentation/income_form_screen.dart';
import 'package:finance_planner/features/income/presentation/income_format.dart';
import 'package:finance_planner/features/income/presentation/income_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

final ThemeData _theme = AppTheme.build(
  const AppearanceSettings(),
  Brightness.light,
);

IncomeItem _item(String name, {bool active = true, bool salary = false}) =>
    IncomeItem(
      id: name,
      name: name,
      expectedAmountMinor: 500000,
      currencyCode: 'MYR',
      frequency: CommitmentFrequency.monthly,
      rule: RecurrenceRule.forFrequency(CommitmentFrequency.monthly),
      startDate: DateTime(2026, 1, 25),
      endDate: null,
      accountId: null,
      accountName: 'Cash',
      categoryId: null,
      note: null,
      isSalary: salary,
      isActive: active,
      nextDue: DateTime(2027, 1, 25),
    );

IncomeDue _due(
  String id,
  DateTime date, {
  bool skipped = false,
  bool received = false,
}) => IncomeDue(
  id: id,
  incomeId: 'Salary',
  dueDate: date,
  expectedAmountMinor: 500000,
  skipped: skipped,
  receivedOn: received ? date : null,
  receivedAmountMinor: received ? 500000 : null,
  transactionId: received ? 'tx-$id' : null,
);

void main() {
  final today = DateTime(2026, 12, 20);

  group('incomeStatus', () {
    test('received wins, then skipped, then the date decides', () {
      expect(
        incomeStatus(_due('a', DateTime(2026, 12, 1), received: true), today),
        IncomeStatus.received,
      );
      expect(
        incomeStatus(_due('a', DateTime(2026, 12, 30), skipped: true), today),
        IncomeStatus.skipped,
      );
      expect(
        incomeStatus(_due('a', DateTime(2026, 12, 1)), today),
        IncomeStatus.overdue,
      );
      expect(incomeStatus(_due('a', today), today), IncomeStatus.dueToday);
      expect(
        incomeStatus(_due('a', DateTime(2026, 12, 30)), today),
        IncomeStatus.upcoming,
      );
    });

    test('only the unreceived, unskipped ones are open', () {
      expect(IncomeStatus.received.isOpen, isFalse);
      expect(IncomeStatus.skipped.isOpen, isFalse);
      expect(IncomeStatus.overdue.isOpen, isTrue);
      expect(IncomeStatus.upcoming.isOpen, isTrue);
    });
  });

  group('IncomeScreen', () {
    Future<void> pump(WidgetTester tester, List<IncomeItem> items) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            incomeListProvider.overrideWith((ref) => Stream.value(items)),
          ],
          child: MaterialApp(theme: _theme, home: const IncomeScreen()),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('shows an empty state and the add button', (tester) async {
      await pump(tester, const []);
      expect(find.text('No recurring income yet'), findsOneWidget);
      expect(find.text('Add income'), findsOneWidget);
    });

    testWidgets('lists active and paused incomes separately', (tester) async {
      await pump(tester, [
        _item('Salary', salary: true),
        _item('Old rental', active: false),
      ]);
      expect(find.text('Active'), findsOneWidget);
      expect(find.text('Paused'), findsOneWidget);
      expect(find.text('Salary'), findsOneWidget);
      expect(find.text('Old rental'), findsOneWidget);
    });
  });

  group('IncomeDetailScreen', () {
    testWidgets('splits expected dates from history', (tester) async {
      tester.view.physicalSize = const Size(800, 3000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final now = dateOnly(DateTime.now());
      final detail = IncomeDetail(
        item: _item('Salary', salary: true),
        dues: [
          _due('1', now.subtract(const Duration(days: 40)), received: true),
          _due('2', now.subtract(const Duration(days: 10)), skipped: true),
          _due('3', now.add(const Duration(days: 20))),
        ],
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            incomeDetailProvider.overrideWith(
              (ref, id) => Stream.value(detail),
            ),
          ],
          child: MaterialApp(
            theme: _theme,
            home: const IncomeDetailScreen(incomeId: 'Salary'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Expected'), findsOneWidget);
      expect(find.text('History'), findsOneWidget);
      expect(find.text('Received'), findsOneWidget);
      expect(find.text('Skipped'), findsOneWidget);
      expect(find.text('Upcoming'), findsOneWidget);
      expect(find.text('Salary'), findsWidgets);
      expect(find.text('Counts as'), findsOneWidget);
    });

    testWidgets('says so when the income is gone', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            incomeDetailProvider.overrideWith((ref, id) => Stream.value(null)),
          ],
          child: MaterialApp(
            theme: _theme,
            home: const IncomeDetailScreen(incomeId: 'x'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('This recurring income no longer exists.'),
        findsOneWidget,
      );
    });
  });

  group('IncomeFormScreen', () {
    Future<void> pump(WidgetTester tester) async {
      tester.view.physicalSize = const Size(800, 3000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            defaultCurrencyProvider.overrideWith((ref) async => 'MYR'),
            accountsWithBalancesProvider.overrideWith(
              (ref) => Stream.value(const <AccountBalance>[]),
            ),
            categoriesProvider.overrideWith(
              (ref) => Stream.value(const <FinanceCategory>[]),
            ),
          ],
          child: MaterialApp(theme: _theme, home: const IncomeFormScreen()),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> save(WidgetTester tester) async {
      await tester.ensureVisible(find.text('Save'));
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
    }

    testWidgets('asks for a name and an account', (tester) async {
      await pump(tester);
      await save(tester);
      expect(find.text('Enter a name'), findsOneWidget);
      expect(
        find.text('Choose the account the money goes into'),
        findsOneWidget,
      );
    });

    testWidgets('rejects an amount that is not a number', (tester) async {
      await pump(tester);
      await tester.enterText(find.widgetWithText(TextField, 'Name'), 'Salary');
      await tester.enterText(
        find.widgetWithText(TextField, 'Amount each time (MYR)'),
        'abc',
      );
      await save(tester);
      expect(
        find.text('Enter the amount as a number, like 5000.00'),
        findsOneWidget,
      );
    });

    testWidgets('offers the salary switch and no custom repeat', (
      tester,
    ) async {
      await pump(tester);
      expect(find.text('This is my salary'), findsOneWidget);
      tester.view.physicalSize = const Size(800, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.tap(find.byType(PickerField<CommitmentFrequency>));
      await tester.pumpAndSettle();
      expect(find.text('Custom'), findsNothing);
      expect(find.text('Monthly'), findsWidgets);
    });
  });
}
