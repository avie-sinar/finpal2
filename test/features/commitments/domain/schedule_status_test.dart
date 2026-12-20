import 'package:finance_planner/features/commitments/domain/schedule_status.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final today = DateTime(2026, 12, 20);

  ScheduleStatus status({
    bool skipped = false,
    int expected = 10000,
    int paid = 0,
    DateTime? due,
  }) =>
      deriveScheduleStatus(
        skipped: skipped,
        expectedMinor: expected,
        paidMinor: paid,
        dueDate: due ?? DateTime(2026, 12, 25),
        today: today,
      );

  test('upcoming, due today and overdue follow the date', () {
    expect(status(due: DateTime(2026, 12, 21)), ScheduleStatus.upcoming);
    expect(status(due: DateTime(2026, 12, 20)), ScheduleStatus.dueToday);
    expect(status(due: DateTime(2026, 12, 19)), ScheduleStatus.overdue);
  });

  test('the time of day never changes the result', () {
    expect(
      deriveScheduleStatus(
        skipped: false,
        expectedMinor: 100,
        paidMinor: 0,
        dueDate: DateTime(2026, 12, 20, 23, 59),
        today: DateTime(2026, 12, 20, 0, 1),
      ),
      ScheduleStatus.dueToday,
    );
  });

  test('payments make it partial, then paid', () {
    expect(status(paid: 4000), ScheduleStatus.partial);
    expect(status(paid: 10000), ScheduleStatus.paid);
    expect(status(paid: 12000), ScheduleStatus.paid);
  });

  test('a late partial payment is still partial, not overdue', () {
    expect(
      status(paid: 4000, due: DateTime(2026, 12, 1)),
      ScheduleStatus.partial,
    );
  });

  test('skipped wins over everything', () {
    expect(
      status(skipped: true, due: DateTime(2026, 12, 1)),
      ScheduleStatus.skipped,
    );
    expect(status(skipped: true, paid: 10000), ScheduleStatus.skipped);
  });

  test('deleting a payment brings the status back', () {
    expect(
        status(paid: 10000, due: DateTime(2026, 12, 1)), ScheduleStatus.paid);
    expect(status(due: DateTime(2026, 12, 1)), ScheduleStatus.overdue);
  });

  test('a zero-amount row counts as paid', () {
    expect(status(expected: 0), ScheduleStatus.paid);
  });

  test('outstanding amount is never negative', () {
    expect(outstandingMinor(expectedMinor: 10000, paidMinor: 4000), 6000);
    expect(outstandingMinor(expectedMinor: 10000, paidMinor: 12000), 0);
  });

  test('isOutstanding', () {
    expect(ScheduleStatus.paid.isOutstanding, isFalse);
    expect(ScheduleStatus.skipped.isOutstanding, isFalse);
    expect(ScheduleStatus.partial.isOutstanding, isTrue);
    expect(ScheduleStatus.overdue.isOutstanding, isTrue);
  });
}
