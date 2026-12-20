import 'package:finance_planner/core/dates/local_date.dart';
import 'package:finance_planner/core/theme/app_theme.dart';
import 'package:finance_planner/core/theme/appearance_settings.dart';
import 'package:finance_planner/features/accounts/data/account_repository.dart';
import 'package:finance_planner/features/accounts/domain/finance_account.dart';
import 'package:finance_planner/features/categories/data/category_repository.dart';
import 'package:finance_planner/features/categories/domain/category.dart';
import 'package:finance_planner/features/commitments/data/commitment_providers.dart';
import 'package:finance_planner/features/commitments/domain/commitment_models.dart';
import 'package:finance_planner/features/commitments/domain/recurrence.dart';
import 'package:finance_planner/features/commitments/presentation/commitment_form_screen.dart';
import 'package:finance_planner/features/commitments/presentation/commitment_format.dart';
import 'package:finance_planner/features/commitments/presentation/commitments_screen.dart';
import 'package:finance_planner/features/foundation/data/profile_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

LedgerCommitment _commitment(
  String name, {
  DateTime? next,
  bool active = true,
  CommitmentFrequency frequency = CommitmentFrequency.monthly,
  RecurrenceRule? rule,
}) =>
    LedgerCommitment(
      id: name,
      name: name,
      expectedAmountMinor: 15000,
      currencyCode: 'MYR',
      frequency: frequency,
      rule: rule ?? RecurrenceRule.forFrequency(frequency),
      startDate: DateTime(2026, 1, 1),
      isActive: active,
      nextDueDate: next,
    );

final ThemeData _theme =
    AppTheme.build(const AppearanceSettings(), Brightness.light);

void main() {
  final today = DateTime(2026, 12, 20);

  group('groupCommitments', () {
    test('splits by next due date, finished and paused', () {
      final sections = groupCommitments([
        _commitment('late', next: DateTime(2026, 12, 1)),
        _commitment('now', next: today),
        _commitment('soon', next: DateTime(2026, 12, 25)),
        _commitment('done'),
        _commitment('off', next: DateTime(2026, 12, 25), active: false),
      ], today);
      expect(
        [for (final s in sections) s.title],
        ['Overdue', 'Due today', 'Coming up', 'Nothing left to pay', 'Paused'],
      );
      expect(
        [for (final s in sections) s.items.single.name],
        ['late', 'now', 'soon', 'done', 'off'],
      );
    });

    test('leaves out empty sections', () {
      final sections = groupCommitments(
        [_commitment('soon', next: DateTime(2026, 12, 25))],
        today,
      );
      expect(sections.map((s) => s.title), ['Coming up']);
    });
  });

  group('describeRule', () {
    test('presets use their label', () {
      expect(
        describeRule(
          RecurrenceRule.forFrequency(CommitmentFrequency.quarterly),
          CommitmentFrequency.quarterly,
        ),
        'Every 3 months',
      );
    });

    test('custom rules are spelled out', () {
      expect(
        describeRule(
          const RecurrenceRule(unit: RecurrenceUnit.weekly, interval: 3),
          CommitmentFrequency.custom,
        ),
        'Every 3 weeks',
      );
      expect(
        describeRule(
          const RecurrenceRule(unit: RecurrenceUnit.monthly),
          CommitmentFrequency.custom,
        ),
        'Every month',
      );
    });
  });

  group('CommitmentsScreen', () {
    Future<void> pump(
      WidgetTester tester,
      List<LedgerCommitment> items,
    ) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            commitmentListProvider.overrideWith((ref) => Stream.value(items)),
          ],
          child: MaterialApp(theme: _theme, home: const CommitmentsScreen()),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('shows an empty state with an add button', (tester) async {
      await pump(tester, const []);
      expect(find.text('No commitments yet'), findsOneWidget);
      expect(find.text('Add commitment'), findsOneWidget);
    });

    testWidgets('lists commitments under their sections', (tester) async {
      final now = dateOnly(DateTime.now());
      await pump(tester, [
        _commitment('Car loan', next: now.subtract(const Duration(days: 3))),
        _commitment('Netflix', next: now.add(const Duration(days: 5))),
        _commitment('Old gym', active: false),
      ]);
      expect(find.text('Overdue'), findsOneWidget);
      expect(find.text('Coming up'), findsOneWidget);
      expect(find.text('Paused'), findsOneWidget);
      expect(find.text('Car loan'), findsOneWidget);
      expect(find.text('Netflix'), findsOneWidget);
      expect(find.text('Old gym'), findsOneWidget);
    });
  });

  group('CommitmentFormScreen', () {
    Future<void> pump(WidgetTester tester) async {
      // Tall enough that the whole form is built (a ListView builds lazily).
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
          child: MaterialApp(theme: _theme, home: const CommitmentFormScreen()),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> save(WidgetTester tester) async {
      await tester.ensureVisible(find.text('Save'));
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
    }

    testWidgets('asks for a name first', (tester) async {
      await pump(tester);
      await save(tester);
      expect(find.text('Enter a name'), findsOneWidget);
    });

    testWidgets('rejects an amount that is not a number', (tester) async {
      await pump(tester);
      await tester.enterText(find.widgetWithText(TextField, 'Name'), 'Rent');
      await tester.enterText(
        find.widgetWithText(TextField, 'Amount each time (MYR)'),
        'abc',
      );
      await save(tester);
      expect(
        find.text('Enter the amount as a number, like 150.00'),
        findsOneWidget,
      );
    });

    testWidgets('rejects a zero amount', (tester) async {
      await pump(tester);
      await tester.enterText(find.widgetWithText(TextField, 'Name'), 'Rent');
      await tester.enterText(
        find.widgetWithText(TextField, 'Amount each time (MYR)'),
        '0',
      );
      await save(tester);
      expect(find.text('Enter an amount above zero'), findsOneWidget);
    });

    testWidgets('has reminder controls, on by default', (tester) async {
      await pump(tester);
      expect(find.text('Remind me'), findsOneWidget);
      expect(find.text('Early reminder'), findsOneWidget);
      expect(find.text('Use my default'), findsOneWidget);
    });

    testWidgets('turning reminders off hides the early reminder', (
      tester,
    ) async {
      await pump(tester);
      await tester.tap(find.byType(SwitchListTile));
      await tester.pumpAndSettle();
      expect(find.text('Early reminder'), findsNothing);
    });
  });
}
