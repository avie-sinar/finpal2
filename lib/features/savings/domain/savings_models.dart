import 'package:finance_planner/features/calculators/domain/finance_math.dart';

/// A deposit (positive) or withdrawal (negative) on a savings goal.
class GoalDeposit {
  const GoalDeposit({
    required this.id,
    required this.goalId,
    required this.amountMinor,
    required this.date,
    this.note,
  });

  final String id;
  final String goalId;
  final int amountMinor;
  final DateTime date;
  final String? note;

  bool get isWithdrawal => amountMinor < 0;
}

/// Where a goal stands today.
enum GoalStatus {
  reached('Reached'),
  onTrack('On track'),
  behind('Behind'),
  overdue('Past the date'),
  open('No date set');

  const GoalStatus(this.label);
  final String label;
}

/// A savings goal with how much has been put towards it.
///
/// (Not named `SavingsGoal`: the generated row class has that name.)
class GoalSummary {
  const GoalSummary({
    required this.id,
    required this.name,
    required this.targetMinor,
    required this.currencyCode,
    required this.startMinor,
    required this.returnPct,
    required this.iconKey,
    required this.isArchived,
    required this.startedOn,
    required this.savedMinor,
    this.targetDate,
    this.colorValue,
    this.note,
    this.lastDepositOn,
  });

  final String id;
  final String name;
  final int targetMinor;
  final String currencyCode;
  final DateTime? targetDate;

  /// What was already saved when the goal was made.
  final int startMinor;
  final double returnPct;
  final String iconKey;
  final int? colorValue;
  final String? note;
  final bool isArchived;

  /// The day the goal was made.
  final DateTime startedOn;

  /// Starting amount plus deposits minus withdrawals.
  final int savedMinor;
  final DateTime? lastDepositOn;

  bool get isReached => savedMinor >= targetMinor;
  int get remainingMinor => isReached ? 0 : targetMinor - savedMinor;

  /// 0 to 1.
  double get progress => targetMinor <= 0
      ? 0
      : (savedMinor / targetMinor).clamp(0.0, 1.0).toDouble();

  /// Whole months from [today] to the target date (0 when it has passed or
  /// there is none).
  int monthsLeft(DateTime today) {
    final date = targetDate;
    if (date == null || !date.isAfter(today)) return 0;
    final days = date.difference(today).inDays;
    return (days / 30.4375).ceil();
  }

  /// What to put away each month to reach the target by the date, or null
  /// when there is no date, it has passed, or the goal is reached.
  int? neededPerMonthMinor(DateTime today) {
    if (isReached || targetDate == null) return null;
    final months = monthsLeft(today);
    if (months < 1) return null;
    return monthlySavingNeeded(
      targetMinor: targetMinor,
      currentMinor: savedMinor,
      ratePa: returnPct,
      months: months,
    );
  }

  GoalStatus status(DateTime today) {
    if (isReached) return GoalStatus.reached;
    final date = targetDate;
    if (date == null) return GoalStatus.open;
    if (!date.isAfter(today)) return GoalStatus.overdue;
    final total = date.difference(startedOn).inDays;
    if (total <= 0) return GoalStatus.onTrack;
    final elapsed = today.difference(startedOn).inDays.clamp(0, total);
    final expected = startMinor + (targetMinor - startMinor) * elapsed / total;
    return savedMinor >= expected ? GoalStatus.onTrack : GoalStatus.behind;
  }

  /// Saved per month so far, counted from the day the goal was made (at
  /// least one month, so a brand-new goal is not read as a huge pace).
  int paceMinorPerMonth(DateTime today) {
    final days = today.difference(startedOn).inDays;
    final months = days < 31 ? 1.0 : days / 30.4375;
    return ((savedMinor - startMinor) / months).round();
  }

  /// When the goal would be reached at the pace so far, or null when that
  /// pace is not above zero.
  DateTime? projectedFinish(DateTime today) {
    if (isReached) return today;
    final pace = paceMinorPerMonth(today);
    if (pace <= 0) return null;
    final months = remainingMinor / pace;
    if (months > 1200) return null;
    return today.add(Duration(days: (months * 30.4375).ceil()));
  }
}

/// The goal to show on the Dashboard: among goals not yet reached, the one
/// with the earliest target date (a passed date counts), otherwise the one
/// furthest along. Null when there is nothing left to save for.
GoalSummary? nearestGoal(List<GoalSummary> goals) {
  GoalSummary? best;
  for (final goal in goals) {
    if (goal.isArchived || goal.isReached) continue;
    if (best == null) {
      best = goal;
      continue;
    }
    final a = goal.targetDate;
    final b = best.targetDate;
    final better = a != null && b != null
        ? a.isBefore(b)
        : a != null
        ? true
        : b != null
        ? false
        : goal.progress > best.progress;
    if (better) best = goal;
  }
  return best;
}

/// What a person enters to make or change a goal.
class GoalInput {
  const GoalInput({
    required this.name,
    required this.targetMinor,
    required this.currencyCode,
    this.targetDate,
    this.startMinor = 0,
    this.returnPct = 0,
    this.iconKey = 'savings',
    this.colorValue,
    this.note,
  });

  final String name;
  final int targetMinor;
  final String currencyCode;
  final DateTime? targetDate;
  final int startMinor;
  final double returnPct;
  final String iconKey;
  final int? colorValue;
  final String? note;
}
