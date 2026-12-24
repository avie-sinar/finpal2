import 'package:finance_planner/features/accounts/domain/finance_account.dart';
import 'package:finance_planner/features/categories/domain/category.dart';
import 'package:finance_planner/features/dashboard/data/dashboard_repository.dart';
import 'package:finance_planner/features/transactions/domain/ledger_transaction.dart';
import 'package:finance_planner/features/transactions/domain/transaction_input.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/test_database.dart';

void main() {
  late TestEnv env;
  late DashboardRepository dashboard;
  late String cash;
  final december = DateTime(2026, 12, 17);

  setUp(() async {
    env = await TestEnv.seeded();
    dashboard = DashboardRepository(env.db, env.profiles);
    cash = await env.accountId('Cash');
  });

  tearDown(() => env.close());

  Future<String> add(
    TxType type,
    int amount, {
    DateTime? on,
    String? categoryName,
    String? toAccountId,
  }) async {
    final kind = type == TxType.income
        ? CategoryKind.income
        : CategoryKind.expense;
    return expectOk(
      await env.transactions.create(
        TransactionInput(
          title: type.label,
          type: type,
          occurredOn: on ?? december,
          accountId: cash,
          toAccountId: toAccountId,
          categoryId: categoryName == null || type == TxType.transfer
              ? null
              : await env.categoryId(categoryName, kind),
          manualAmountMinor: amount,
        ),
      ),
    );
  }

  test('month summary adds income and spending for that month only', () async {
    await add(TxType.income, 500000, categoryName: 'Salary');
    await add(TxType.expense, 12000, categoryName: 'Groceries');
    await add(TxType.expense, 3000);
    // Another month, and a transfer: neither counts.
    await add(TxType.expense, 99999, on: DateTime(2026, 11, 30));
    final bank = expectOk(
      await env.accounts.create(
        name: 'Bank',
        type: AccountType.bank,
        currencyCode: 'MYR',
        openingBalanceMinor: 0,
      ),
    );
    await add(TxType.transfer, 7777, toAccountId: bank.id);

    final summary = await dashboard.watchMonthSummary(december).first;
    expect(summary.income.minorUnits, 500000);
    expect(summary.expense.minorUnits, 15000);
    expect(summary.net.minorUnits, 485000);
    expect(summary.income.currencyCode, 'MYR');
  });

  test('a deleted transaction is left out', () async {
    final id = await add(TxType.expense, 4000, categoryName: 'Groceries');
    await add(TxType.expense, 1000, categoryName: 'Groceries');
    expectOk(await env.transactions.softDelete(id));

    final summary = await dashboard.watchMonthSummary(december).first;
    expect(summary.expense.minorUnits, 1000);
  });

  test('an empty month is all zeros', () async {
    final summary = await dashboard.watchMonthSummary(december).first;
    expect(summary.income.isZero, isTrue);
    expect(summary.expense.isZero, isTrue);
  });

  test('top categories are ranked with their share of spending', () async {
    await add(TxType.expense, 6000, categoryName: 'Groceries');
    await add(TxType.expense, 2000, categoryName: 'Groceries');
    await add(TxType.expense, 1500, categoryName: 'Fuel');
    await add(TxType.expense, 500);

    final top = await dashboard.watchTopExpenseCategories(december).first;
    expect(top.map((c) => c.name), ['Groceries', 'Fuel', 'Uncategorised']);
    expect(top.map((c) => c.amount.minorUnits), [8000, 1500, 500]);
    expect(top.first.shareBasisPoints, 8000);
    expect(top[1].shareBasisPoints, 1500);
    expect(top.last.categoryId, isNull);
  });

  test('the limit keeps only the biggest categories', () async {
    await add(TxType.expense, 3000, categoryName: 'Groceries');
    await add(TxType.expense, 2000, categoryName: 'Fuel');
    await add(TxType.expense, 1000, categoryName: 'Shopping');

    final top = await dashboard
        .watchTopExpenseCategories(december, limit: 2)
        .first;
    expect(top.map((c) => c.name), ['Groceries', 'Fuel']);
    // Shares are of all spending, not just the rows shown.
    expect(top.first.shareBasisPoints, 5000);
  });
}
