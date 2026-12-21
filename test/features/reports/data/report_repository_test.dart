import 'package:finance_planner/features/accounts/domain/finance_account.dart';
import 'package:finance_planner/features/categories/domain/category.dart';
import 'package:finance_planner/features/reports/data/report_repository.dart';
import 'package:finance_planner/features/reports/domain/report_calculator.dart';
import 'package:finance_planner/features/transactions/domain/ledger_transaction.dart';
import 'package:finance_planner/features/transactions/domain/transaction_input.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/test_database.dart';

void main() {
  late TestEnv env;
  late ReportRepository repo;
  late String groceries;
  late String fuel;
  late String salary;
  final december = DateTime(2026, 12);

  setUp(() async {
    env = await TestEnv.seeded();
    repo = ReportRepository(env.db, env.profiles);
    groceries = await env.categoryId('Groceries', CategoryKind.expense);
    fuel = await env.categoryId('Fuel', CategoryKind.expense);
    salary = await env.categoryId('Salary', CategoryKind.income);
  });

  tearDown(() => env.close());

  Future<String> add(
    int amount, {
    String title = 'x',
    TxType type = TxType.expense,
    String? categoryId,
    DateTime? on,
    String? notes,
    String account = 'Cash',
    String? toAccountId,
  }) async =>
      expectOk(
        await env.transactions.create(
          TransactionInput(
            title: title,
            type: type,
            occurredOn: on ?? DateTime(2026, 12, 10),
            accountId: await env.accountId(account),
            toAccountId: toAccountId,
            categoryId: categoryId,
            notes: notes,
            manualAmountMinor: amount,
          ),
        ),
      );

  group('spending', () {
    test('adds up expenses by category inside the range only', () async {
      await add(3000, categoryId: groceries);
      await add(2000, categoryId: groceries, on: DateTime(2026, 12, 31));
      await add(1500, categoryId: fuel);
      await add(9999, categoryId: fuel, on: DateTime(2026, 11, 30));
      await add(9999, categoryId: fuel, on: DateTime(2027));
      final report = await repo.spending(
        from: december,
        toExclusive: DateTime(2027),
      );
      expect(report.totalMinor, 6500);
      expect(report.slices.map((s) => s.categoryId), [groceries, fuel]);
      expect(report.slices.first.totalMinor, 5000);
      expect(report.currencyCode, 'MYR');
    });

    test('income, transfers and deleted rows are not spending', () async {
      await add(3000, categoryId: groceries);
      await add(500000, type: TxType.income, categoryId: salary);
      final savings = expectOk(
        await env.accounts.create(
          name: 'Savings pot',
          type: AccountType.savings,
          currencyCode: 'MYR',
          openingBalanceMinor: 0,
        ),
      );
      await add(7000, type: TxType.transfer, toAccountId: savings.id);
      final gone = await add(4000, categoryId: fuel);
      expectOk(await env.transactions.softDelete(gone));
      final report = await repo.spending(
        from: december,
        toExclusive: DateTime(2027),
      );
      expect(report.totalMinor, 3000);
      expect(report.slices.single.categoryId, groceries);
    });

    test('a subcategory is reported under its parent', () async {
      final snacks = expectOk(
        await env.categories.create(
          name: 'Snacks',
          kind: CategoryKind.expense,
          parentId: groceries,
        ),
      );
      await add(3000, categoryId: groceries);
      await add(2000, categoryId: snacks.id);
      final report = await repo.spending(
        from: december,
        toExclusive: DateTime(2027),
      );
      expect(report.slices.single.categoryId, groceries);
      expect(report.slices.single.totalMinor, 5000);
      expect(report.labels[groceries]!.name, 'Groceries');
    });

    test('uses the stored default-currency amount', () async {
      final usd = expectOk(
        await env.accounts.create(
          name: 'Dollar wallet',
          type: AccountType.cash,
          currencyCode: 'USD',
          openingBalanceMinor: 0,
        ),
      );
      expectOk(
        await env.transactions.create(
          TransactionInput(
            title: 'Coffee beans',
            type: TxType.expense,
            occurredOn: DateTime(2026, 12, 5),
            accountId: usd.id,
            categoryId: groceries,
            manualAmountMinor: 1000,
            exchangeRateMicro: 4500000,
          ),
        ),
      );
      final report = await repo.spending(
        from: december,
        toExclusive: DateTime(2027),
      );
      expect(report.totalMinor, 4500);
    });

    test('an empty range has no slices', () async {
      final report = await repo.spending(
        from: december,
        toExclusive: DateTime(2027),
      );
      expect(report.totalMinor, 0);
      expect(report.slices, isEmpty);
    });
  });

  group('trend', () {
    test('has one point per month, zero where nothing happened', () async {
      await add(1000, on: DateTime(2026, 12, 1));
      await add(250000,
          type: TxType.income, categoryId: salary, on: DateTime(2026, 12, 25));
      await add(4000, on: DateTime(2026, 10, 31));
      await add(8000, on: DateTime(2026, 6, 30));
      final report = await repo.trend(endMonth: december, months: 3);
      expect(report.points.map((p) => p.month), [
        DateTime(2026, 10),
        DateTime(2026, 11),
        DateTime(2026, 12),
      ]);
      expect(report.points.map((p) => p.expenseMinor), [4000, 0, 1000]);
      expect(report.points.map((p) => p.incomeMinor), [0, 0, 250000]);
    });

    test('crosses a year boundary and ignores transfers', () async {
      final savings = expectOk(
        await env.accounts.create(
          name: 'Savings pot',
          type: AccountType.savings,
          currencyCode: 'MYR',
          openingBalanceMinor: 0,
        ),
      );
      await add(9000, type: TxType.transfer, toAccountId: savings.id);
      await add(700, on: DateTime(2026, 12, 20));
      await add(300, on: DateTime(2027, 1, 2));
      final report = await repo.trend(endMonth: DateTime(2027, 2), months: 3);
      expect(report.points.map((p) => p.month.month), [12, 1, 2]);
      expect(report.points.map((p) => p.expenseMinor), [700, 300, 0]);
    });
  });

  group('comparison', () {
    test('compares with the month before, biggest change first', () async {
      await add(5000, categoryId: groceries, on: DateTime(2026, 11, 5));
      await add(2000, categoryId: fuel, on: DateTime(2026, 11, 6));
      await add(8000, categoryId: groceries);
      await add(1000);
      final report = await repo.comparison(december);
      expect(report.previousMonth, DateTime(2026, 11));
      expect(report.currentTotalMinor, 9000);
      expect(report.previousTotalMinor, 7000);
      expect(report.changes.map((c) => c.categoryId), [groceries, fuel, null]);
      expect(report.changes.first.changeMinor, 3000);
      expect(report.changes.first.changeBasisPoints, 6000);
    });

    test('works across the start of a year', () async {
      await add(1200, categoryId: fuel, on: DateTime(2026, 12, 8));
      await add(1500, categoryId: fuel, on: DateTime(2027, 1, 8));
      final report = await repo.comparison(DateTime(2027, 1, 15));
      expect(report.month, DateTime(2027));
      expect(report.previousMonth, DateTime(2026, 12));
      expect(report.changes.single.changeMinor, 300);
    });
  });

  group('summary', () {
    test('puts the month, trend and comparison together', () async {
      await add(1000, categoryId: groceries);
      await add(300000, type: TxType.income, categoryId: salary);
      final summary = await repo.summary(december);
      expect(summary.totals.incomeMinor, 300000);
      expect(summary.totals.expenseMinor, 1000);
      expect(summary.trend.points, hasLength(6));
      expect(summary.trend.points.last.month, december);
      expect(summary.spending.totalMinor, 1000);
      expect(summary.comparison.currentTotalMinor, 1000);
      expect(summary.currencyCode, 'MYR');
    });
  });

  group('export rows', () {
    test('lists everything oldest first, with names', () async {
      final savings = expectOk(
        await env.accounts.create(
          name: 'Savings pot',
          type: AccountType.savings,
          currencyCode: 'MYR',
          openingBalanceMinor: 0,
        ),
      );
      await add(2500,
          title: 'Lunch',
          categoryId: groceries,
          notes: 'with Sam',
          on: DateTime(2026, 12, 12));
      await add(7000,
          title: 'Top up',
          type: TxType.transfer,
          toAccountId: savings.id,
          on: DateTime(2026, 12, 3));
      await add(999, title: 'Outside', on: DateTime(2027));
      final rows = await repo.exportRows(
        from: december,
        toExclusive: DateTime(2027),
      );
      expect(rows.map((r) => r.title), ['Top up', 'Lunch']);
      expect(rows.first.type, 'transfer');
      expect(rows.first.toAccount, 'Savings pot');
      expect(rows.first.category, isNull);
      expect(rows.last.category, 'Groceries');
      expect(rows.last.account, 'Cash');
      expect(rows.last.date, '2026-12-12');
      expect(rows.last.amountMinor, 2500);
      expect(rows.last.baseCurrencyCode, 'MYR');
      expect(rows.last.notes, 'with Sam');
    });

    test('a subcategory is written as Parent / Child', () async {
      final snacks = expectOk(
        await env.categories.create(
          name: 'Snacks',
          kind: CategoryKind.expense,
          parentId: groceries,
        ),
      );
      await add(300, categoryId: snacks.id);
      final rows = await repo.exportRows(
        from: december,
        toExclusive: DateTime(2027),
      );
      expect(rows.single.category, 'Groceries / Snacks');
    });

    test('deleted transactions are left out', () async {
      final id = await add(300);
      expectOk(await env.transactions.softDelete(id));
      final rows = await repo.exportRows(
        from: december,
        toExclusive: DateTime(2027),
      );
      expect(rows, isEmpty);
    });
  });

  test('slice shares are against all spending', () async {
    await add(7500, categoryId: groceries);
    await add(2500, categoryId: fuel);
    final report = await repo.spending(
      from: december,
      toExclusive: DateTime(2027),
    );
    expect(report.slices.map((s) => s.shareBasisPoints), [7500, 2500]);
    expect(report.slices.first.kind, SliceKind.category);
  });
}
