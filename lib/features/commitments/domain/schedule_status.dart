import 'package:finance_planner/core/dates/local_date.dart';

/// What a schedule row looks like to the user. Only `skipped` is stored; the
/// rest is derived from payments and today's date, so a clock change, an
/// edited amount or a deleted payment can never leave a stale status.
enum ScheduleStatus {
  skipped('Skipped'),
  paid('Paid'),
  partial('Partly paid'),
  dueToday('Due today'),
  overdue('Overdue'),
  upcoming('Upcoming');

  const ScheduleStatus(this.label);
  final String label;

  /// True while money is still expected for this row.
  bool get isOutstanding =>
      this == partial ||
      this == dueToday ||
      this == overdue ||
      this == upcoming;
}

/// Derives the status of one schedule row.
///
/// [paidMinor] is the sum of its live (not deleted) payments. Order matters:
/// skipped wins, then the payment state, then the date.
ScheduleStatus deriveScheduleStatus({
  required bool skipped,
  required int expectedMinor,
  required int paidMinor,
  required DateTime dueDate,
  required DateTime today,
}) {
  if (skipped) return ScheduleStatus.skipped;
  if (paidMinor >= expectedMinor && (paidMinor > 0 || expectedMinor == 0)) {
    return ScheduleStatus.paid;
  }
  if (paidMinor > 0) return ScheduleStatus.partial;
  final due = dateOnly(dueDate);
  final now = dateOnly(today);
  if (due.isBefore(now)) return ScheduleStatus.overdue;
  if (due == now) return ScheduleStatus.dueToday;
  return ScheduleStatus.upcoming;
}

/// What is still to pay on a row: never negative (an overpayment is not a
/// credit against the next due date).
int outstandingMinor({required int expectedMinor, required int paidMinor}) {
  final left = expectedMinor - paidMinor;
  return left < 0 ? 0 : left;
}
