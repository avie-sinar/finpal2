import 'package:finance_planner/features/savings/data/savings_repository.dart';
import 'package:finance_planner/features/savings/domain/savings_models.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/test_database.dart';

void main() {
  late TestEnv env;
  late SavingsRepository repo;

  setUp(() async {
    env = await TestEnv.seeded();
    repo = SavingsRepository(env.db, env.profiles);
  });

  tearDown(() => env.db.close());

  GoalInput input({
    String name = 'Holiday',
    int target = 1000000,
    int start = 0,
    DateTime? date,
  }) => GoalInput(
    name: name,
    targetMinor: target,
    currencyCode: 'MYR',
    startMinor: start,
    targetDate: date,
  );

  Future<String> make({int start = 0}) async =>
      expectOk(await repo.createGoal(input(start: start)));

  Future<List<GoalSummary>> goals({bool archived = false}) =>
      repo.watchGoals(archived: archived).first;

  test('a new goal starts with its starting amount', () async {
    final id = await make(start: 20000);
    final list = await goals();
    expect(list.single.id, id);
    expect(list.single.name, 'Holiday');
    expect(list.single.savedMinor, 20000);
    expect(list.single.progress, 0.02);
    expect(list.single.lastDepositOn, isNull);
  });

  test('the date and options are kept', () async {
    expectOk(
      await repo.createGoal(
        GoalInput(
          name: ' Car ',
          targetMinor: 5000000,
          currencyCode: 'MYR',
          targetDate: DateTime(2028, 3, 15),
          returnPct: 3.5,
          iconKey: 'directions_car',
          colorValue: 0xFF123456,
          note: '  new one  ',
        ),
      ),
    );
    final g = (await goals()).single;
    expect(g.name, 'Car');
    expect(g.targetDate, DateTime(2028, 3, 15));
    expect(g.returnPct, 3.5);
    expect(g.iconKey, 'directions_car');
    expect(g.colorValue, 0xFF123456);
    expect(g.note, 'new one');
  });

  test('bad input is refused', () async {
    expectErr(await repo.createGoal(input(name: '  ')));
    expectErr(await repo.createGoal(input(name: 'x' * 61)));
    expectErr(await repo.createGoal(input(target: 0)));
    expectErr(await repo.createGoal(input(start: -1)));
    expectErr(
      await repo.createGoal(
        const GoalInput(
          name: 'a',
          targetMinor: 100,
          currencyCode: 'MYR',
          returnPct: 120,
        ),
      ),
    );
    expect(await goals(), isEmpty);
  });

  test('deposits add up and the last one is remembered', () async {
    final id = await make();
    expectOk(
      await repo.addDeposit(
        goalId: id,
        amountMinor: 50000,
        date: DateTime(2026, 12, 1),
      ),
    );
    expectOk(
      await repo.addDeposit(
        goalId: id,
        amountMinor: 30000,
        date: DateTime(2026, 12, 15),
        note: 'bonus',
      ),
    );
    final g = (await goals()).single;
    expect(g.savedMinor, 80000);
    expect(g.lastDepositOn, DateTime(2026, 12, 15));
    final deposits = await repo.watchDeposits(id).first;
    expect(deposits.map((d) => d.amountMinor), [30000, 50000]);
    expect(deposits.first.note, 'bonus');
  });

  test('a withdrawal lowers the total but cannot go below zero', () async {
    final id = await make();
    expectOk(
      await repo.addDeposit(
        goalId: id,
        amountMinor: 10000,
        date: DateTime(2026, 12, 1),
      ),
    );
    expectOk(
      await repo.addDeposit(
        goalId: id,
        amountMinor: -4000,
        date: DateTime(2026, 12, 2),
      ),
    );
    expect((await goals()).single.savedMinor, 6000);
    expectErr(
      await repo.addDeposit(
        goalId: id,
        amountMinor: -6001,
        date: DateTime(2026, 12, 3),
      ),
    );
    expect((await goals()).single.savedMinor, 6000);
    expectErr(
      await repo.addDeposit(
        goalId: id,
        amountMinor: 0,
        date: DateTime(2026, 12, 3),
      ),
    );
  });

  test('deleting a deposit takes it off the total', () async {
    final id = await make();
    final first = expectOk(
      await repo.addDeposit(
        goalId: id,
        amountMinor: 10000,
        date: DateTime(2026, 12, 1),
      ),
    );
    expectOk(await repo.deleteDeposit(first));
    expect((await goals()).single.savedMinor, 0);
    expect(await repo.watchDeposits(id).first, isEmpty);
    expectErr(await repo.deleteDeposit(first));
  });

  test('a deposit cannot be removed if a withdrawal depends on it', () async {
    final id = await make();
    final deposit = expectOk(
      await repo.addDeposit(
        goalId: id,
        amountMinor: 10000,
        date: DateTime(2026, 12, 1),
      ),
    );
    expectOk(
      await repo.addDeposit(
        goalId: id,
        amountMinor: -8000,
        date: DateTime(2026, 12, 2),
      ),
    );
    expectErr(await repo.deleteDeposit(deposit));
    expect((await goals()).single.savedMinor, 2000);
  });

  test('editing a goal changes it and keeps the deposits', () async {
    final id = await make();
    expectOk(
      await repo.addDeposit(
        goalId: id,
        amountMinor: 10000,
        date: DateTime(2026, 12, 1),
      ),
    );
    expectOk(
      await repo.updateGoal(
        id,
        input(name: 'Trip', target: 2000000, date: DateTime(2027, 1, 1)),
      ),
    );
    final g = (await goals()).single;
    expect(g.name, 'Trip');
    expect(g.targetMinor, 2000000);
    expect(g.targetDate, DateTime(2027, 1, 1));
    expect(g.savedMinor, 10000);
    expectErr(await repo.updateGoal('missing', input()));
  });

  test('archived goals move to their own list', () async {
    final id = await make();
    expectOk(await repo.setArchived(id, archived: true));
    expect(await goals(), isEmpty);
    expect((await goals(archived: true)).single.isArchived, isTrue);
    expectOk(await repo.setArchived(id, archived: false));
    expect((await goals()).length, 1);
  });

  test('deleting a goal removes it and its deposits', () async {
    final id = await make();
    expectOk(
      await repo.addDeposit(
        goalId: id,
        amountMinor: 10000,
        date: DateTime(2026, 12, 1),
      ),
    );
    expectOk(await repo.deleteGoal(id));
    expect(await goals(), isEmpty);
    expect(await repo.getGoal(id), isNull);
    expect(await repo.watchDeposits(id).first, isEmpty);
    expectErr(
      await repo.addDeposit(
        goalId: id,
        amountMinor: 100,
        date: DateTime(2026, 12, 2),
      ),
    );
  });

  test('the list updates when a deposit is added', () async {
    final id = await make();
    final updates = repo.watchGoals();
    final future = expectLater(
      updates.map((l) => l.single.savedMinor),
      emitsInOrder([0, 5000]),
    );
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expectOk(
      await repo.addDeposit(
        goalId: id,
        amountMinor: 5000,
        date: DateTime(2026, 12, 1),
      ),
    );
    await future;
  });
}
