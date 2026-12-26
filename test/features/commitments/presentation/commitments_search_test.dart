import 'package:finance_planner/core/dates/local_date.dart';
import 'package:finance_planner/core/theme/app_theme.dart';
import 'package:finance_planner/core/theme/appearance_settings.dart';
import 'package:finance_planner/features/accounts/data/account_repository.dart';
import 'package:finance_planner/features/categories/data/category_repository.dart';
import 'package:finance_planner/features/commitments/data/commitment_providers.dart';
import 'package:finance_planner/features/commitments/domain/commitment_models.dart';
import 'package:finance_planner/features/commitments/domain/recurrence.dart';
import 'package:finance_planner/features/commitments/presentation/commitments_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

LedgerCommitment _c(String name, int amount, {DateTime? next}) =>
    LedgerCommitment(
      id: name,
      name: name,
      expectedAmountMinor: amount,
      currencyCode: 'MYR',
      frequency: CommitmentFrequency.monthly,
      rule: RecurrenceRule.forFrequency(CommitmentFrequency.monthly),
      startDate: DateTime(2026, 1, 1),
      isActive: true,
      nextDueDate: next,
    );

void main() {
  final now = dateOnly(DateTime.now());
  final items = [
    _c('Car loan', 85000, next: now.add(const Duration(days: 2))),
    _c('Netflix', 5500, next: now.add(const Duration(days: 5))),
  ];

  Future<void> pump(WidgetTester tester, List<LedgerCommitment> list) async {
    tester.view.physicalSize = const Size(800, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          commitmentListProvider.overrideWith((ref) => Stream.value(list)),
          categoriesProvider.overrideWith((ref) => Stream.value(const [])),
          accountsWithBalancesProvider.overrideWith(
            (ref) => Stream.value(const []),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.build(const AppearanceSettings(), Brightness.light),
          home: const CommitmentsScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('search narrows the list by name', (tester) async {
    await pump(tester, items);
    await tester.tap(find.byTooltip('Search'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'net');
    await tester.pumpAndSettle();
    expect(find.text('Netflix'), findsOneWidget);
    expect(find.text('Car loan'), findsNothing);
  });

  testWidgets('search understands amount comparisons', (tester) async {
    await pump(tester, items);
    await tester.tap(find.byTooltip('Search'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '<=100');
    await tester.pumpAndSettle();
    expect(find.text('Netflix'), findsOneWidget);
    expect(find.text('Car loan'), findsNothing);
    await tester.enterText(find.byType(TextField), '>100');
    await tester.pumpAndSettle();
    expect(find.text('Car loan'), findsOneWidget);
    expect(find.text('Netflix'), findsNothing);
  });

  testWidgets('no match shows a message and clearing restores the list', (
    tester,
  ) async {
    await pump(tester, items);
    await tester.tap(find.byTooltip('Search'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'zzz');
    await tester.pumpAndSettle();
    expect(
      find.text('Nothing matches your search or filters.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Clear search and filters'));
    await tester.pumpAndSettle();
    expect(find.text('Car loan'), findsOneWidget);
    expect(find.text('Netflix'), findsOneWidget);
  });

  testWidgets('the filter sheet filters by status', (tester) async {
    await pump(tester, [
      _c('Car loan', 85000, next: now.subtract(const Duration(days: 3))),
      ...items.skip(1),
    ]);
    await tester.tap(find.byTooltip('Filter'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Overdue').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();
    expect(find.text('Car loan'), findsOneWidget);
    expect(find.text('Netflix'), findsNothing);
  });

  testWidgets('search and filter buttons are hidden with no commitments', (
    tester,
  ) async {
    await pump(tester, const []);
    expect(find.byTooltip('Search'), findsNothing);
    expect(find.byTooltip('Filter'), findsNothing);
  });
}
