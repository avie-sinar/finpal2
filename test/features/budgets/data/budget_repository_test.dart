import 'package:finance_planner/features/budgets/data/budget_repository.dart';
import 'package:finance_planner/features/budgets/domain/budget_calculator.dart';
import 'package:finance_planner/features/categories/domain/category.dart';
import 'package:finance_planner/features/transactions/domain/ledger_transaction.dart';
import 'package:finance_planner/features/transactions/domain/transaction_input.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/test_database.dart';

void main() {
  late TestEnv env;
  late BudgetRepository repo;
  late String groceries;
  late String fuel;
  final december = DateTime(2026, 12);

  setUp(() async {
    env = await TestEnv.seeded();
    repo = BudgetRepository(env.db, env.profiles);
    groceries = await env.categoryId('Groceries', CategoryKind.expense);
    fuel = await env.categoryId('Fuel', CategoryKind.expense);
  });

  tearDown(() => env.close());

  Future<void> spend(
    int amount, {
    String? categoryId,
    DateTime? on,
    TxType type = TxType.expense,
  }) async {
    expectOk(
      await env.transactions.create(
        TransactionInput(
          title: 'x',
          type: type,
          occurredOn: on ?? DateTime(2026, 12, 10),
          accountId: await env.accountId('Cash'),
          categoryId: categoryId,
          manualAmountMinor: amount,
        ),
      ),
    );
  }

  Future<int> liveRows() async =>
      (await env.db
              .customSelect(
                'SELECT COUNT(*) AS n FROM budget_categories '
                'WHERE deleted_at IS NULL',
              )
              .getSingle())
          .read<int>('n');

  test('an empty month has no lines and the default currency', () async {
    final view = await repo.getMonth(december);
    expect(view.data.lines, isEmpty);
    expect(view.currencyCode, 'MYR');
    expect(view.month, december);
  });

  test('a recurring limit applies to any month', () async {
    expectOk(await repo.setLimit(categoryId: groceries, limitMinor: 50000));
    for (final m in [DateTime(2026, 12), DateTime(2027, 3)]) {
      final line = (await repo.getMonth(m)).data.lines.single;
      expect(line.limitMinor, 50000);
      expect(line.isOverride, isFalse);
    }
  });

  test(
    'a month limit replaces the recurring one for that month only',
    () async {
      expectOk(await repo.setLimit(categoryId: groceries, limitMinor: 50000));
      expectOk(
        await repo.setLimit(
          categoryId: groceries,
          limitMinor: 80000,
          month: december,
        ),
      );
      final dec = (await repo.getMonth(december)).data.lines.single;
      expect(dec.limitMinor, 80000);
      expect(dec.isOverride, isTrue);
      final jan = (await repo.getMonth(DateTime(2027))).data.lines.single;
      expect(jan.limitMinor, 50000);
    },
  );

  test('removing a month limit returns to the recurring limit', () async {
    expectOk(await repo.setLimit(categoryId: groceries, limitMinor: 50000));
    expectOk(
      await repo.setLimit(
        categoryId: groceries,
        limitMinor: 80000,
        month: december,
      ),
    );
    await repo.removeLimit(categoryId: groceries, month: december);
    expect((await repo.getMonth(december)).data.lines.single.limitMinor, 50000);
  });

  test('removing the recurring limit removes the line', () async {
    expectOk(await repo.setLimit(categoryId: groceries, limitMinor: 50000));
    await repo.removeLimit(categoryId: groceries);
    expect((await repo.getMonth(december)).data.lines, isEmpty);
  });

  test('setting a limit again updates it without a second row', () async {
    expectOk(await repo.setLimit(categoryId: groceries, limitMinor: 50000));
    expectOk(await repo.setLimit(categoryId: groceries, limitMinor: 60000));
    expect(await liveRows(), 1);
    expect((await repo.getMonth(december)).data.lines.single.limitMinor, 60000);
  });

  test('a limit can be set again after it was removed', () async {
    expectOk(await repo.setLimit(categoryId: groceries, limitMinor: 50000));
    await repo.removeLimit(categoryId: groceries);
    expectOk(await repo.setLimit(categoryId: groceries, limitMinor: 70000));
    expect((await repo.getMonth(december)).data.lines.single.limitMinor, 70000);
  });

  test('a limit of zero is allowed', () async {
    expectOk(await repo.setLimit(categoryId: fuel, limitMinor: 0));
    expect((await repo.getMonth(december)).data.lines.single.limitMinor, 0);
  });

  group('validation', () {
    test('refuses a negative limit', () async {
      expect(
        (await repo.setLimit(categoryId: groceries, limitMinor: -1)).isOk,
        isFalse,
      );
    });

    test('refuses income categories', () async {
      final salary = await env.categoryId('Salary', CategoryKind.income);
      expect(
        (await repo.setLimit(categoryId: salary, limitMinor: 100)).isOk,
        isFalse,
      );
    });

    test('refuses an unknown category', () async {
      expect(
        (await repo.setLimit(categoryId: 'nope', limitMinor: 100)).isOk,
        isFalse,
      );
    });

    test('commitment categories can be budgeted', () async {
      final rent = await env.categoryId('Rent', CategoryKind.commitment);
      expectOk(await repo.setLimit(categoryId: rent, limitMinor: 120000));
    });
  });

  group('spending', () {
    test('counts only this month\'s expenses', () async {
      expectOk(await repo.setLimit(categoryId: groceries, limitMinor: 50000));
      await spend(12000, categoryId: groceries);
      await spend(99999, categoryId: groceries, on: DateTime(2026, 11, 30));
      await spend(
        77777,
        categoryId: await env.categoryId('Salary', CategoryKind.income),
        type: TxType.income,
      );
      final view = await repo.getMonth(december);
      expect(view.data.lines.single.spentMinor, 12000);
      expect(view.data.unbudgetedSpentMinor, 0);
    });

    test('spending outside budgets and uncategorised is reported', () async {
      expectOk(await repo.setLimit(categoryId: groceries, limitMinor: 50000));
      await spend(4000, categoryId: fuel);
      await spend(1500);
      final view = await repo.getMonth(december);
      expect(view.data.unbudgetedSpentMinor, 5500);
    });

    test('a budget includes its subcategories', () async {
      final sub = expectOk(
        await env.categories.create(
          name: 'Snacks',
          kind: CategoryKind.expense,
          parentId: groceries,
        ),
      );
      expectOk(await repo.setLimit(categoryId: groceries, limitMinor: 50000));
      await spend(3000, categoryId: groceries);
      await spend(2000, categoryId: sub.id);
      final view = await repo.getMonth(december);
      expect(view.data.lines.single.spentMinor, 5000);
      expect(view.data.totalSpentOnBudgetedMinor, 5000);
    });

    test('over the limit is reported as over', () async {
      expectOk(await repo.setLimit(categoryId: groceries, limitMinor: 10000));
      await spend(10500, categoryId: groceries);
      final view = await repo.getMonth(december);
      expect(view.data.lines.single.status, BudgetStatus.over);
      expect(view.data.overCount, 1);
    });
  });

  test('labels carry the category name', () async {
    final view = await repo.getMonth(december);
    expect(view.labels[groceries]!.name, 'Groceries');
  });

  test('the stream updates after a new expense', () async {
    expectOk(await repo.setLimit(categoryId: groceries, limitMinor: 50000));
    final spentValues = <int>[];
    final sub = repo
        .watchMonth(december)
        .listen((v) => spentValues.add(v.data.lines.single.spentMinor));
    await Future<void>.delayed(const Duration(milliseconds: 100));
    await spend(2500, categoryId: groceries);
    await Future<void>.delayed(const Duration(milliseconds: 100));
    await sub.cancel();
    expect(spentValues.first, 0);
    expect(spentValues.last, 2500);
  });

  test('monthKey pads the month', () {
    expect(BudgetRepository.monthKey(DateTime(2026, 3)), '2026-03');
  });
}
