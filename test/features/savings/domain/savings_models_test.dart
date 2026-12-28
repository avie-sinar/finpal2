import 'package:finance_planner/features/savings/domain/savings_models.dart';
import 'package:flutter_test/flutter_test.dart';

GoalSummary goal({
  int target = 1000000,
  int saved = 0,
  int start = 0,
  DateTime? date,
  DateTime? startedOn,
  double returnPct = 0,
}) => GoalSummary(
  id: 'g',
  name: 'Holiday',
  targetMinor: target,
  currencyCode: 'MYR',
  startMinor: start,
  returnPct: returnPct,
  iconKey: 'savings',
  isArchived: false,
  startedOn: startedOn ?? DateTime(2026, 1, 1),
  savedMinor: saved,
  targetDate: date,
);

void main() {
  final today = DateTime(2026, 7, 1);

  group('progress', () {
    test('is saved over target, capped at 100%', () {
      expect(goal(saved: 250000).progress, 0.25);
      expect(goal(saved: 2000000).progress, 1);
      expect(goal(saved: 0).progress, 0);
    });

    test('remaining and reached', () {
      expect(goal(saved: 400000).remainingMinor, 600000);
      expect(goal(saved: 400000).isReached, isFalse);
      expect(goal(saved: 1000000).isReached, isTrue);
      expect(goal(saved: 1200000).remainingMinor, 0);
    });
  });

  group('status', () {
    test('reached wins over everything', () {
      expect(
        goal(saved: 1000000, date: DateTime(2026, 2, 1)).status(today),
        GoalStatus.reached,
      );
    });

    test('no date is open', () {
      expect(goal(saved: 10).status(today), GoalStatus.open);
    });

    test('a passed date that is not reached is overdue', () {
      expect(
        goal(saved: 10, date: DateTime(2026, 6, 1)).status(today),
        GoalStatus.overdue,
      );
    });

    test('on track when saved is at least the straight-line share', () {
      // 1 Jan -> 31 Dec is 364 days; by 1 Jul 181 days passed (about 49.7%).
      final date = DateTime(2026, 12, 31);
      expect(goal(saved: 600000, date: date).status(today), GoalStatus.onTrack);
      expect(goal(saved: 300000, date: date).status(today), GoalStatus.behind);
    });
  });

  group('months left and monthly need', () {
    test('months are counted up from the days left', () {
      expect(goal(date: DateTime(2026, 7, 31)).monthsLeft(today), 1);
      expect(goal(date: DateTime(2027, 7, 1)).monthsLeft(today), 12);
      expect(goal(date: DateTime(2026, 6, 1)).monthsLeft(today), 0);
      expect(goal().monthsLeft(today), 0);
    });

    test('needed per month spreads what is left', () {
      final g = goal(target: 1200000, saved: 0, date: DateTime(2027, 7, 1));
      expect(g.neededPerMonthMinor(today), 100000);
    });

    test('no figure without a date, once passed, or when reached', () {
      expect(goal().neededPerMonthMinor(today), isNull);
      expect(
        goal(date: DateTime(2026, 6, 1)).neededPerMonthMinor(today),
        isNull,
      );
      expect(
        goal(
          saved: 1000000,
          date: DateTime(2027, 7, 1),
        ).neededPerMonthMinor(today),
        isNull,
      );
    });

    test('a return lowers the monthly need', () {
      final plain = goal(target: 1200000, date: DateTime(2027, 7, 1));
      final grown = goal(
        target: 1200000,
        date: DateTime(2027, 7, 1),
        returnPct: 6,
      );
      expect(
        grown.neededPerMonthMinor(today)!,
        lessThan(plain.neededPerMonthMinor(today)!),
      );
    });
  });

  group('pace and projection', () {
    test('a young goal counts as one month of saving', () {
      final g = goal(saved: 50000, startedOn: DateTime(2026, 6, 20));
      expect(g.paceMinorPerMonth(today), 50000);
    });

    test('pace averages over the months since the goal began', () {
      // 1 Jan to 1 Jul is 181 days, about 5.95 months.
      final g = goal(saved: 600000);
      expect(g.paceMinorPerMonth(today), closeTo(100840, 100));
    });

    test('starting money is not counted as pace', () {
      final g = goal(saved: 500000, start: 500000);
      expect(g.paceMinorPerMonth(today), 0);
      expect(g.projectedFinish(today), isNull);
    });

    test('projection from the pace', () {
      final g = goal(
        target: 1200000,
        saved: 600000,
        startedOn: DateTime(2026, 6, 1),
      );
      // 30 days: counted as one month, 600,000 a month, one month to go.
      final finish = g.projectedFinish(today)!;
      expect(finish.difference(today).inDays, closeTo(31, 1));
    });

    test('a reached goal finishes today', () {
      expect(goal(saved: 1000000).projectedFinish(today), today);
    });
  });

  group('nearestGoal', () {
    GoalSummary named(
      String id, {
      int saved = 0,
      DateTime? date,
      bool archived = false,
    }) => GoalSummary(
      id: id,
      name: id,
      targetMinor: 1000000,
      currencyCode: 'MYR',
      startMinor: 0,
      returnPct: 0,
      iconKey: 'savings',
      isArchived: archived,
      startedOn: DateTime(2026, 1, 1),
      savedMinor: saved,
      targetDate: date,
    );

    test('is null when nothing is left to save for', () {
      expect(nearestGoal(const []), isNull);
      expect(nearestGoal([named('a', saved: 1000000)]), isNull);
      expect(nearestGoal([named('a', archived: true)]), isNull);
    });

    test('prefers the earliest target date', () {
      final result = nearestGoal([
        named('late', date: DateTime(2028, 1, 1)),
        named('soon', date: DateTime(2027, 1, 1)),
        named('open', saved: 900000),
      ]);
      expect(result?.id, 'soon');
    });

    test('a goal with a date comes before one without', () {
      final result = nearestGoal([
        named('open', saved: 900000),
        named('dated', date: DateTime(2030, 1, 1)),
      ]);
      expect(result?.id, 'dated');
    });

    test('without dates, the furthest along wins', () {
      final result = nearestGoal([
        named('a', saved: 100000),
        named('b', saved: 600000),
      ]);
      expect(result?.id, 'b');
    });
  });
}
