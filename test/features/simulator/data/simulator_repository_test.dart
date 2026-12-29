import 'package:finance_planner/features/categories/domain/category.dart';
import 'package:finance_planner/features/commitments/domain/recurrence.dart';
import 'package:finance_planner/features/simulator/data/simulator_repository.dart';
import 'package:finance_planner/features/simulator/domain/simulator_models.dart';
import 'package:finance_planner/features/transactions/domain/ledger_transaction.dart';
import 'package:finance_planner/features/transactions/domain/transaction_input.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/test_database.dart';

void main() {
  late TestEnv env;
  late SimulatorRepository repo;
  late String groceries;
  late String salary;
  final today = DateTime(2026, 12, 15);

  setUp(() async {
    env = await TestEnv.seeded();
    repo = SimulatorRepository(env.db, env.profiles);
    groceries = await env.categoryId('Groceries', CategoryKind.expense);
    salary = await env.categoryId('Salary', CategoryKind.income);
  });

  tearDown(() => env.close());

  Future<void> add(
    int amount,
    DateTime on, {
    TxType type = TxType.expense,
    String? categoryId,
  }) async {
    expectOk(
      await env.transactions.create(
        TransactionInput(
          title: 'x',
          type: type,
          occurredOn: on,
          accountId: await env.accountId('Cash'),
          categoryId: categoryId,
          manualAmountMinor: amount,
        ),
      ),
    );
  }

  test('no history means no data', () async {
    final baseline = await repo.baseline(today: today);
    expect(baseline.hasData, isFalse);
    expect(baseline.categories, isEmpty);
  });

  test('averages the last three full months', () async {
    await add(
      300000,
      DateTime(2026, 9, 25),
      type: TxType.income,
      categoryId: salary,
    );
    await add(
      300000,
      DateTime(2026, 10, 25),
      type: TxType.income,
      categoryId: salary,
    );
    await add(
      300000,
      DateTime(2026, 11, 25),
      type: TxType.income,
      categoryId: salary,
    );
    await add(30000, DateTime(2026, 9, 5), categoryId: groceries);
    await add(60000, DateTime(2026, 11, 5), categoryId: groceries);
    await add(9000, DateTime(2026, 10, 7));
    final baseline = await repo.baseline(today: today);
    expect(baseline.monthsOfData, 3);
    expect(baseline.incomeMinor, 300000);
    expect(baseline.categories.first.key, groceries);
    expect(baseline.categories.first.minor, 30000);
    expect(baseline.categories.last.key, uncategorisedKey);
    expect(baseline.categories.last.minor, 3000);
  });

  test('the current month and older months are left out', () async {
    await add(100000, DateTime(2026, 12, 3), categoryId: groceries);
    await add(100000, DateTime(2026, 8, 31), categoryId: groceries);
    final baseline = await repo.baseline(today: today);
    expect(baseline.hasData, isFalse);
  });

  test('transfers are not counted and the balance is read', () async {
    await add(
      50000,
      DateTime(2026, 11, 2),
      type: TxType.income,
      categoryId: salary,
    );
    await add(20000, DateTime(2026, 11, 3), categoryId: groceries);
    final baseline = await repo.baseline(today: today);
    expect(baseline.incomeMinor, 50000);
    expect(baseline.expenseMinor, 20000);
    expect(baseline.startBalanceMinor, 30000);
  });

  group('monthlyEquivalent', () {
    test('averages each frequency to a month', () {
      expect(monthlyEquivalent(10000, CommitmentFrequency.monthly), 10000);
      expect(monthlyEquivalent(12000, CommitmentFrequency.yearly), 1000);
      expect(monthlyEquivalent(30000, CommitmentFrequency.quarterly), 10000);
      expect(monthlyEquivalent(1200, CommitmentFrequency.weekly), 5200);
      expect(monthlyEquivalent(1200, CommitmentFrequency.biweekly), 2600);
      expect(monthlyEquivalent(1000, CommitmentFrequency.custom), isNull);
    });
  });

  group('scenarios', () {
    late ScenarioRepository scenarios;
    const lever = Lever(
      id: 'l1',
      kind: LeverKind.spendingCut,
      categoryKey: 'food',
      categoryName: 'Food',
      percent: 15,
    );

    setUp(() => scenarios = ScenarioRepository(env.db));

    test('saves and reads back the changes', () async {
      expectOk(
        await scenarios.save(
          name: ' Cut food ',
          months: 24,
          levers: const [lever],
        ),
      );
      final list = await scenarios.watch().first;
      expect(list.single.name, 'Cut food');
      expect(list.single.months, 24);
      expect(list.single.levers.single.percent, 15);
      expect(list.single.levers.single.categoryName, 'Food');
    });

    test('needs a name and at least one change', () async {
      expectErr(
        await scenarios.save(name: ' ', months: 12, levers: const [lever]),
      );
      expectErr(await scenarios.save(name: 'Empty', months: 12, levers: []));
      expect(await scenarios.watch().first, isEmpty);
    });

    test('a deleted scenario disappears', () async {
      final id = expectOk(
        await scenarios.save(name: 'A', months: 12, levers: const [lever]),
      );
      await scenarios.delete(id);
      expect(await scenarios.watch().first, isEmpty);
    });

    test('the newest scenario comes first', () async {
      expectOk(
        await scenarios.save(name: 'Old', months: 12, levers: const [lever]),
      );
      await Future<void>.delayed(const Duration(milliseconds: 5));
      expectOk(
        await scenarios.save(name: 'New', months: 12, levers: const [lever]),
      );
      final names = (await scenarios.watch().first).map((s) => s.name);
      expect(names, ['New', 'Old']);
    });
  });
}
