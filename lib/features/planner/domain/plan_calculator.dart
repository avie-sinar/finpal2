/// Pure monthly-plan arithmetic. Amounts are integer minor units of the
/// default currency.
library;

/// One thing the user plans to spend on this month, besides commitments.
class PlannedItem {
  const PlannedItem({
    required this.name,
    required this.amountMinor,
    this.categoryId,
    this.id,
  });

  /// The stored row; null for an item that has not been saved.
  final String? id;
  final String name;
  final int amountMinor;
  final String? categoryId;
}

/// What the user typed for the month.
class PlanFigures {
  const PlanFigures({
    this.salaryMinor = 0,
    this.extraIncomeMinor = 0,
    this.savingsTargetMinor = 0,
    this.investmentTargetMinor = 0,
    this.items = const [],
    this.carriedFrom,
    this.salaryFromIncome = false,
    this.extraFromIncome = false,
    int? storedSalaryMinor,
    int? storedExtraMinor,
  }) : storedSalaryMinor = storedSalaryMinor ?? salaryMinor,
       storedExtraMinor = storedExtraMinor ?? extraIncomeMinor;

  final int salaryMinor;
  final int extraIncomeMinor;
  final int savingsTargetMinor;
  final int investmentTargetMinor;
  final List<PlannedItem> items;

  /// Set when the month has no plan of its own yet and the four figures are
  /// those of this earlier month. Nothing is stored until the month is edited.
  final DateTime? carriedFrom;

  /// True when [salaryMinor] / [extraIncomeMinor] are the month's expected
  /// recurring income instead of a typed figure.
  final bool salaryFromIncome;
  final bool extraFromIncome;

  /// What is stored for the month, whatever recurring income says. Saving the
  /// figures keeps these, so a recurring income never overwrites them.
  final int storedSalaryMinor;
  final int storedExtraMinor;
}

/// A commitment's unpaid due date falling in the month.
class PlannedCommitment {
  const PlannedCommitment({
    required this.commitmentId,
    required this.name,
    required this.dueDate,
    required this.outstandingMinor,
    required this.inDefaultCurrency,
  });

  final String commitmentId;
  final String name;
  final DateTime dueDate;
  final int outstandingMinor;

  /// Rows in another currency cannot be added without a rate, so they are
  /// listed but left out of the totals.
  final bool inDefaultCurrency;
}

class PlanSummary {
  const PlanSummary({
    required this.incomeMinor,
    required this.commitmentsMinor,
    required this.plannedMinor,
    required this.targetsMinor,
    required this.leftMinor,
    required this.excludedCommitments,
  });

  /// Salary plus extra income.
  final int incomeMinor;

  /// Unpaid commitment due dates in the month (default currency only).
  final int commitmentsMinor;

  /// The user's own planned expenses.
  final int plannedMinor;

  /// Savings plus investment targets.
  final int targetsMinor;

  /// Income minus everything above; negative means the plan is over income.
  final int leftMinor;

  /// Commitment rows left out because they are in another currency.
  final int excludedCommitments;

  bool get isOverPlanned => leftMinor < 0;
}

/// Summarises the plan.
///
/// Commitments that are already paid are not passed in: their money is in
/// the actuals, and counting them again would double it.
PlanSummary summarisePlan({
  required PlanFigures figures,
  required List<PlannedCommitment> commitments,
}) {
  final counted = commitments.where((c) => c.inDefaultCurrency);
  final commitmentsMinor = counted.fold<int>(
    0,
    (sum, c) => sum + c.outstandingMinor,
  );
  final plannedMinor = figures.items.fold<int>(
    0,
    (sum, i) => sum + i.amountMinor,
  );
  final targets = figures.savingsTargetMinor + figures.investmentTargetMinor;
  final income = figures.salaryMinor + figures.extraIncomeMinor;
  return PlanSummary(
    incomeMinor: income,
    commitmentsMinor: commitmentsMinor,
    plannedMinor: plannedMinor,
    targetsMinor: targets,
    leftMinor: income - commitmentsMinor - plannedMinor - targets,
    excludedCommitments: commitments.length - counted.length,
  );
}

/// Plan against what actually happened.
class PlanVsActual {
  const PlanVsActual({
    required this.incomeVarianceMinor,
    required this.spendingVarianceMinor,
  });

  /// Actual income minus planned income; positive is better than planned.
  final int incomeVarianceMinor;

  /// Planned spending minus actual spending; positive means under plan.
  final int spendingVarianceMinor;
}

/// [actualSpentMinor] is all expense spending so far, including paid
/// commitments, compared with commitments (paid or not) plus planned items.
PlanVsActual comparePlan({
  required PlanSummary summary,
  required int paidCommitmentsMinor,
  required int actualIncomeMinor,
  required int actualSpentMinor,
}) {
  final plannedSpending =
      summary.commitmentsMinor + paidCommitmentsMinor + summary.plannedMinor;
  return PlanVsActual(
    incomeVarianceMinor: actualIncomeMinor - summary.incomeMinor,
    spendingVarianceMinor: plannedSpending - actualSpentMinor,
  );
}

/// One month of the outlook: its summary as the Planner would show it.
class PlanOutlookRow {
  const PlanOutlookRow({required this.month, required this.summary});

  final DateTime month;
  final PlanSummary summary;
}

/// The sum of [rows], for the total line under the outlook table.
PlanSummary totalOutlook(List<PlanOutlookRow> rows) {
  var income = 0;
  var commitments = 0;
  var planned = 0;
  var targets = 0;
  var left = 0;
  var excluded = 0;
  for (final row in rows) {
    final s = row.summary;
    income += s.incomeMinor;
    commitments += s.commitmentsMinor;
    planned += s.plannedMinor;
    targets += s.targetsMinor;
    left += s.leftMinor;
    excluded += s.excludedCommitments;
  }
  return PlanSummary(
    incomeMinor: income,
    commitmentsMinor: commitments,
    plannedMinor: planned,
    targetsMinor: targets,
    leftMinor: left,
    excludedCommitments: excluded,
  );
}
