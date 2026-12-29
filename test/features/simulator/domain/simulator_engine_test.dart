import 'package:finance_planner/features/simulator/domain/simulator_engine.dart';
import 'package:finance_planner/features/simulator/domain/simulator_models.dart';
import 'package:flutter_test/flutter_test.dart';

const _baseline = SimBaseline(
  currencyCode: 'MYR',
  monthsOfData: 3,
  incomeMinor: 500000,
  startBalanceMinor: 100000,
  categories: [
    CategoryAverage(key: 'food', name: 'Food', minor: 150000),
    CategoryAverage(key: 'fuel', name: 'Fuel', minor: 50000),
  ],
);

Lever _lever(
  LeverKind kind, {
  double percent = 0,
  int amount = 0,
  String key = allSpendingKey,
  int from = 1,
  int? to,
}) => Lever(
  id: 'l',
  kind: kind,
  percent: percent,
  amountMinor: amount,
  categoryKey: key,
  fromMonth: from,
  toMonth: to,
);

void main() {
  SimResult run(List<Lever> levers, {int months = 6}) =>
      simulate(baseline: _baseline, levers: levers, months: months);

  test('baseline figures add up', () {
    expect(_baseline.expenseMinor, 200000);
    expect(_baseline.surplusMinor, 300000);
  });

  test('without changes both paths are the same', () {
    final result = run(const []);
    expect(result.plain.first.netMinor, 300000);
    expect(result.plain.first.balanceMinor, 400000);
    expect(result.plain.last.balanceMinor, 100000 + 6 * 300000);
    expect(result.finalDifferenceMinor, 0);
    expect(result.monthlyDifferenceMinor, 0);
  });

  test('cutting one category saves its share every month', () {
    final result = run([
      _lever(LeverKind.spendingCut, percent: 20, key: 'food'),
    ]);
    expect(result.monthlyDifferenceMinor, 30000);
    expect(result.finalDifferenceMinor, 6 * 30000);
  });

  test('cutting all spending', () {
    final result = run([_lever(LeverKind.spendingCut, percent: 10)]);
    expect(result.monthlyDifferenceMinor, 20000);
  });

  test('cuts add up but never go past 100%', () {
    final result = run([
      _lever(LeverKind.spendingCut, percent: 70, key: 'fuel'),
      _lever(LeverKind.spendingCut, percent: 70, key: 'fuel'),
    ]);
    expect(result.changed.first.expenseMinor, 150000);
  });

  test('a cut only applies from its month', () {
    final result = run([
      _lever(LeverKind.spendingCut, percent: 100, key: 'fuel', from: 4),
    ]);
    expect(result.changed[2].expenseMinor, 200000);
    expect(result.changed[3].expenseMinor, 150000);
  });

  test('income can rise or drop', () {
    expect(
      run([
        _lever(LeverKind.incomeChange, percent: 10),
      ]).changed.first.incomeMinor,
      550000,
    );
    expect(
      run([
        _lever(LeverKind.incomeChange, percent: -20, from: 2),
      ]).changed.map((m) => m.incomeMinor).take(2),
      [500000, 400000],
    );
  });

  test('a one-off hits only its month', () {
    final out = run([_lever(LeverKind.oneOff, amount: -120000, from: 2)]);
    expect(out.changed[0].expenseMinor, 200000);
    expect(out.changed[1].expenseMinor, 320000);
    expect(out.changed[2].expenseMinor, 200000);
    expect(out.finalDifferenceMinor, -120000);
    final windfall = run([_lever(LeverKind.oneOff, amount: 50000, from: 3)]);
    expect(windfall.changed[2].incomeMinor, 550000);
    expect(windfall.finalDifferenceMinor, 50000);
  });

  test('a new monthly cost runs from its month to its end', () {
    final result = run([
      _lever(LeverKind.recurring, amount: 80000, from: 2, to: 4),
    ]);
    expect(result.changed.map((m) => m.expenseMinor), [
      200000,
      280000,
      280000,
      280000,
      200000,
      200000,
    ]);
    expect(result.finalDifferenceMinor, -240000);
  });

  test('a cost without an end lasts to the horizon', () {
    final result = run([_lever(LeverKind.recurring, amount: 10000)]);
    expect(result.finalDifferenceMinor, -60000);
  });

  test('finds the first month the balance goes negative', () {
    final result = run([_lever(LeverKind.recurring, amount: 450000)]);
    // Kept each month: 300000 - 450000 = -150000, from 100000.
    expect(result.firstNegativeMonth(result.changed), 1);
    expect(result.firstNegativeMonth(result.plain), isNull);
  });

  test('income never goes below zero', () {
    final result = run([_lever(LeverKind.incomeChange, percent: -100)]);
    expect(result.changed.first.incomeMinor, 0);
  });

  test('a longer horizon gives more months', () {
    expect(run(const [], months: 24).months, 24);
  });

  group('commitments and goals', () {
    const withExtras = SimBaseline(
      currencyCode: 'MYR',
      monthsOfData: 3,
      incomeMinor: 500000,
      startBalanceMinor: 0,
      categories: [CategoryAverage(key: 'food', name: 'Food', minor: 200000)],
      commitments: [SimCommitment(id: 'c1', name: 'Gym', monthlyMinor: 15000)],
      goals: [
        SimGoal(
          id: 'g1',
          name: 'Holiday',
          remainingMinor: 120000,
          paceMinorPerMonth: 10000,
        ),
        SimGoal(
          id: 'g2',
          name: 'Stalled',
          remainingMinor: 50000,
          paceMinorPerMonth: 0,
        ),
      ],
    );

    test('pausing a commitment lowers spending for its months', () {
      final result = simulate(
        baseline: withExtras,
        levers: const [
          Lever(
            id: 'p',
            kind: LeverKind.pauseCommitment,
            refId: 'c1',
            amountMinor: 15000,
            fromMonth: 2,
            toMonth: 3,
          ),
        ],
        months: 4,
      );
      expect(result.changed.map((m) => m.expenseMinor), [
        200000,
        185000,
        185000,
        200000,
      ]);
      expect(result.finalDifferenceMinor, 30000);
    });

    test('spending never goes below zero', () {
      final result = simulate(
        baseline: withExtras,
        levers: const [
          Lever(id: 'p', kind: LeverKind.pauseCommitment, amountMinor: 900000),
        ],
        months: 1,
      );
      expect(result.changed.first.expenseMinor, 0);
    });

    test('saving more for a goal lowers the balance', () {
      final result = simulate(
        baseline: withExtras,
        levers: const [
          Lever(
            id: 's',
            kind: LeverKind.goalSaving,
            refId: 'g1',
            amountMinor: 20000,
          ),
        ],
        months: 3,
      );
      expect(result.finalDifferenceMinor, -60000);
    });

    test('goal outcomes compare the pace with the extra saving', () {
      final outcomes = goalOutcomes(
        baseline: withExtras,
        levers: const [
          Lever(
            id: 's',
            kind: LeverKind.goalSaving,
            refId: 'g1',
            amountMinor: 20000,
          ),
          Lever(
            id: 't',
            kind: LeverKind.goalSaving,
            refId: 'g2',
            amountMinor: 10000,
          ),
        ],
      );
      expect(outcomes.length, 2);
      // 120000 left at 10000 a month is 12 months; at 30000 it is 4.
      expect(outcomes.first.plainMonths, 12);
      expect(outcomes.first.changedMonths, 4);
      // A goal with no pace is only reached with the extra: 50000 / 10000.
      expect(outcomes.last.plainMonths, isNull);
      expect(outcomes.last.changedMonths, 5);
    });

    test('goals without a change are left out', () {
      expect(goalOutcomes(baseline: withExtras, levers: const []), isEmpty);
    });

    test('an extra that ends stops counting', () {
      final outcomes = goalOutcomes(
        baseline: withExtras,
        levers: const [
          Lever(
            id: 's',
            kind: LeverKind.goalSaving,
            refId: 'g1',
            amountMinor: 20000,
            toMonth: 2,
          ),
        ],
      );
      // 30000 + 30000, then 10000 a month: 60000 + 10000 * 6 = 120000.
      expect(outcomes.single.changedMonths, 8);
    });
  });

  test('a change survives being saved as JSON', () {
    const lever = Lever(
      id: 'x',
      kind: LeverKind.goalSaving,
      label: 'Holiday',
      refId: 'g1',
      amountMinor: 12345,
      fromMonth: 2,
      toMonth: 9,
      percent: 12.5,
      categoryKey: 'food',
      categoryName: 'Food',
    );
    final back = Lever.fromJson(lever.toJson());
    expect(back.kind, LeverKind.goalSaving);
    expect(back.refId, 'g1');
    expect(back.amountMinor, 12345);
    expect(back.toMonth, 9);
    expect(back.percent, 12.5);
    expect(back.categoryName, 'Food');
  });
}
