import 'package:finance_planner/core/theme/app_theme.dart';
import 'package:finance_planner/core/theme/appearance_settings.dart';
import 'package:finance_planner/features/transactions/data/transaction_providers.dart';
import 'package:finance_planner/features/transactions/domain/ledger_transaction.dart';
import 'package:finance_planner/features/transactions/domain/transaction_filter.dart';
import 'package:finance_planner/features/transactions/presentation/transactions_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _Scoped extends TransactionFilterNotifier {
  @override
  TransactionFilter build() => TransactionFilter(
        type: TxType.expense,
        from: DateTime(2026, 12),
        to: DateTime(2026, 12, 31),
        categoryIds: const {'food'},
        scopeLabel: 'Groceries',
      );
}

void main() {
  testWidgets('says what a report opened it for, and Clear removes that',
      (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          transactionFilterProvider.overrideWith(_Scoped.new),
          transactionListProvider.overrideWith(
            (ref) => Stream.value(const <LedgerTransaction>[]),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.build(const AppearanceSettings(), Brightness.light),
          home: const TransactionsScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Showing Groceries'), findsOneWidget);
    expect(find.text('Dec 2026'), findsOneWidget);

    final container = ProviderScope.containerOf(
      tester.element(find.byType(TransactionsScreen)),
    );
    await tester.tap(find.text('Clear'));
    await tester.pumpAndSettle();
    expect(find.text('Showing Groceries'), findsNothing);
    final filter = container.read(transactionFilterProvider);
    expect(filter.categoryIds, isEmpty);
    // The period and type stay as they were.
    expect(filter.type, TxType.expense);
    expect(filter.from, DateTime(2026, 12));
  });
}
