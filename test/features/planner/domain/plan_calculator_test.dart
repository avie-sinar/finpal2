import 'package:finance_planner/features/planner/domain/plan_calculator.dart';
import 'package:flutter_test/flutter_test.dart';

PlannedCommitment _due(int amount, {bool base = true, String id = 'c'}) =>
    PlannedCommitment(
      commitmentId: id,
      name: 'Bill',
      dueDate: DateTime(2026, 12, 25),
      outstandingMinor: amount,
      inDefaultCurrency: base,
    );

void main() {
  group('summarisePlan', () {
    test('income minus commitments, planned items and targets', () {
      final summary = summarisePlan(
        figures: const PlanFigures(
          salaryMinor: 500000,
          extraIncomeMinor: 50000,
          savingsTargetMinor: 60000,
          investmentTargetMinor: 40000,
          items: [
            PlannedItem(name: 'Groceries', amountMinor: 120000),
            PlannedItem(name: 'Fuel', amountMinor: 30000),
          ],
        ),
        commitments: [
          _due(150000),
          _due(80000, id: 'd'),
        ],
      );
      expect(summary.incomeMinor, 550000);
      expect(summary.commitmentsMinor, 230000);
      expect(summary.plannedMinor, 150000);
      expect(summary.targetsMinor, 100000);
      expect(summary.leftMinor, 70000);
      expect(summary.isOverPlanned, isFalse);
    });

    test('a plan above income is flagged and negative', () {
      final summary = summarisePlan(
        figures: const PlanFigures(
          salaryMinor: 100000,
          items: [PlannedItem(name: 'Trip', amountMinor: 150000)],
        ),
        commitments: const [],
      );
      expect(summary.leftMinor, -50000);
      expect(summary.isOverPlanned, isTrue);
    });

    test('commitments in another currency are listed but not added', () {
      final summary = summarisePlan(
        figures: const PlanFigures(salaryMinor: 100000),
        commitments: [
          _due(10000),
          _due(99999, base: false, id: 'usd'),
        ],
      );
      expect(summary.commitmentsMinor, 10000);
      expect(summary.excludedCommitments, 1);
      expect(summary.leftMinor, 90000);
    });

    test('an empty plan is all zero', () {
      final summary = summarisePlan(
        figures: const PlanFigures(),
        commitments: const [],
      );
      expect(summary.leftMinor, 0);
      expect(summary.isOverPlanned, isFalse);
    });
  });

  group('comparePlan', () {
    final summary = summarisePlan(
      figures: const PlanFigures(
        salaryMinor: 500000,
        items: [PlannedItem(name: 'Groceries', amountMinor: 100000)],
      ),
      commitments: [_due(150000)],
    );

    test('under plan on spending and above on income are positive', () {
      final result = comparePlan(
        summary: summary,
        paidCommitmentsMinor: 50000,
        actualIncomeMinor: 520000,
        actualSpentMinor: 250000,
      );
      expect(result.incomeVarianceMinor, 20000);
      // plan 150000 + 50000 + 100000 = 300000; spent 250000
      expect(result.spendingVarianceMinor, 50000);
    });

    test('overspending is negative', () {
      final result = comparePlan(
        summary: summary,
        paidCommitmentsMinor: 0,
        actualIncomeMinor: 500000,
        actualSpentMinor: 300000,
      );
      expect(result.spendingVarianceMinor, -50000);
      expect(result.incomeVarianceMinor, 0);
    });
  });

  group('totalOutlook', () {
    test('adds every column and keeps negative months negative', () {
      PlanOutlookRow row(int month, int salary, int due) => PlanOutlookRow(
        month: DateTime(2026, month),
        summary: summarisePlan(
          figures: PlanFigures(salaryMinor: salary, savingsTargetMinor: 1000),
          commitments: [_due(due)],
        ),
      );
      final total = totalOutlook([row(1, 10000, 2000), row(2, 3000, 5000)]);
      expect(total.incomeMinor, 13000);
      expect(total.commitmentsMinor, 7000);
      expect(total.targetsMinor, 2000);
      expect(total.leftMinor, (10000 - 2000 - 1000) + (3000 - 5000 - 1000));
    });

    test('is all zero for no rows', () {
      expect(totalOutlook(const []).leftMinor, 0);
    });
  });
}
