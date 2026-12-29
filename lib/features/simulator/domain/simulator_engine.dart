import 'package:finance_planner/features/simulator/domain/simulator_models.dart';

int _percentOf(int minor, double percent) => (minor * percent / 100).round();

/// Runs the baseline for [months] months, with and without [levers].
/// Pure: no database, no clock.
SimResult simulate({
  required SimBaseline baseline,
  required List<Lever> levers,
  required int months,
}) {
  SimMonth month(int index, List<Lever> active) {
    var income = baseline.incomeMinor;
    var expense = 0;
    for (final category in baseline.categories) {
      var cut = 0.0;
      for (final lever in active) {
        if (lever.kind != LeverKind.spendingCut || !lever.activeIn(index)) {
          continue;
        }
        if (lever.categoryKey == allSpendingKey ||
            lever.categoryKey == category.key) {
          cut += lever.percent;
        }
      }
      final double kept = cut >= 100 ? 0.0 : (cut < 0 ? 100.0 : 100.0 - cut);
      expense += _percentOf(category.minor, kept);
    }
    for (final lever in active) {
      if (!lever.activeIn(index)) continue;
      switch (lever.kind) {
        case LeverKind.spendingCut:
          break;
        case LeverKind.incomeChange:
          income += _percentOf(baseline.incomeMinor, lever.percent);
        case LeverKind.oneOff:
          if (index != lever.fromMonth) break;
          if (lever.amountMinor >= 0) {
            income += lever.amountMinor;
          } else {
            expense += -lever.amountMinor;
          }
        case LeverKind.recurring:
        case LeverKind.goalSaving:
          expense += lever.amountMinor;
        case LeverKind.pauseCommitment:
          expense -= lever.amountMinor;
      }
    }
    if (income < 0) income = 0;
    if (expense < 0) expense = 0;
    return SimMonth(
      month: index,
      incomeMinor: income,
      expenseMinor: expense,
      balanceMinor: 0,
    );
  }

  List<SimMonth> path(List<Lever> active) {
    final result = <SimMonth>[];
    var balance = baseline.startBalanceMinor;
    for (var index = 1; index <= months; index++) {
      final raw = month(index, active);
      balance += raw.netMinor;
      result.add(
        SimMonth(
          month: index,
          incomeMinor: raw.incomeMinor,
          expenseMinor: raw.expenseMinor,
          balanceMinor: balance,
        ),
      );
    }
    return result;
  }

  return SimResult(plain: path(const []), changed: path(levers));
}

/// When a goal would be reached, in months from now (1 is next month).
class GoalOutcome {
  const GoalOutcome({
    required this.goal,
    required this.plainMonths,
    required this.changedMonths,
  });

  final SimGoal goal;

  /// Null when the goal would not be reached within 50 years.
  final int? plainMonths;
  final int? changedMonths;
}

/// For each goal that a "save more" change is about: when it is reached at
/// the pace so far, and when with the extra saving.
List<GoalOutcome> goalOutcomes({
  required SimBaseline baseline,
  required List<Lever> levers,
}) {
  int? reach(SimGoal goal, Iterable<Lever> extra) {
    var saved = 0;
    for (var month = 1; month <= 600; month++) {
      saved += goal.paceMinorPerMonth;
      for (final lever in extra) {
        if (lever.activeIn(month)) saved += lever.amountMinor;
      }
      if (saved >= goal.remainingMinor) return month;
    }
    return null;
  }

  final result = <GoalOutcome>[];
  for (final goal in baseline.goals) {
    final extra = [
      for (final lever in levers)
        if (lever.kind == LeverKind.goalSaving && lever.refId == goal.id) lever,
    ];
    if (extra.isEmpty) continue;
    result.add(
      GoalOutcome(
        goal: goal,
        plainMonths: reach(goal, const []),
        changedMonths: reach(goal, extra),
      ),
    );
  }
  return result;
}
