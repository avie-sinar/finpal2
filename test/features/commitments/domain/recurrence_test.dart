import 'package:finance_planner/core/dates/local_date.dart';
import 'package:finance_planner/features/commitments/domain/recurrence.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const service = RecurrenceService();

  List<String> dates(
    RecurrenceRule rule,
    String start,
    String to, {
    String? from,
  }) =>
      [
        for (final d in service.expand(
          rule,
          start: parseIsoDate(start),
          to: parseIsoDate(to),
          from: from == null ? null : parseIsoDate(from),
        ))
          formatIsoDate(d),
      ];

  group('monthly', () {
    test('keeps the same day each month', () {
      expect(
        dates(
          RecurrenceRule.forFrequency(CommitmentFrequency.monthly),
          '2026-01-15',
          '2026-04-30',
        ),
        ['2026-01-15', '2026-02-15', '2026-03-15', '2026-04-15'],
      );
    });

    test('day 31 clamps to the last day and returns to 31 later', () {
      expect(
        dates(
          RecurrenceRule.forFrequency(CommitmentFrequency.monthly, dueDay: 31),
          '2026-01-01',
          '2026-05-31',
        ),
        ['2026-01-31', '2026-02-28', '2026-03-31', '2026-04-30', '2026-05-31'],
      );
    });

    test('February has 29 days in a leap year', () {
      expect(
        dates(
          RecurrenceRule.forFrequency(CommitmentFrequency.monthly, dueDay: 30),
          '2028-02-01',
          '2028-03-31',
        ),
        ['2028-02-29', '2028-03-30'],
      );
    });

    test('a due day before the start day begins next month', () {
      expect(
        dates(
          RecurrenceRule.forFrequency(CommitmentFrequency.monthly, dueDay: 5),
          '2026-03-20',
          '2026-05-31',
        ),
        ['2026-04-05', '2026-05-05'],
      );
    });

    test('crosses the year end', () {
      expect(
        dates(
          RecurrenceRule.forFrequency(CommitmentFrequency.monthly),
          '2026-11-10',
          '2027-02-28',
        ),
        ['2026-11-10', '2026-12-10', '2027-01-10', '2027-02-10'],
      );
    });

    test('quarterly and half-yearly are intervals over months', () {
      expect(
        dates(
          RecurrenceRule.forFrequency(CommitmentFrequency.quarterly),
          '2026-01-31',
          '2026-12-31',
        ),
        ['2026-01-31', '2026-04-30', '2026-07-31', '2026-10-31'],
      );
      expect(
        dates(
          RecurrenceRule.forFrequency(CommitmentFrequency.halfYearly),
          '2026-03-01',
          '2027-12-31',
        ),
        ['2026-03-01', '2026-09-01', '2027-03-01', '2027-09-01'],
      );
    });
  });

  group('weekly and daily', () {
    test('weekly repeats on the start weekday', () {
      expect(
        dates(
          RecurrenceRule.forFrequency(CommitmentFrequency.weekly),
          '2026-12-17',
          '2027-01-07',
        ),
        ['2026-12-17', '2026-12-24', '2026-12-31', '2027-01-07'],
      );
    });

    test('biweekly skips a week', () {
      expect(
        dates(
          RecurrenceRule.forFrequency(CommitmentFrequency.biweekly),
          '2026-12-17',
          '2027-01-20',
        ),
        ['2026-12-17', '2026-12-31', '2027-01-14'],
      );
    });

    test('a chosen weekday moves the first date forward', () {
      // 2026-12-17 is a Thursday; ask for Monday (1).
      expect(
        dates(
          const RecurrenceRule(unit: RecurrenceUnit.weekly, byWeekday: 1),
          '2026-12-17',
          '2027-01-04',
        ),
        ['2026-12-21', '2026-12-28', '2027-01-04'],
      );
    });

    test('daily with an interval', () {
      expect(
        dates(
          const RecurrenceRule(unit: RecurrenceUnit.daily, interval: 10),
          '2026-12-25',
          '2027-01-15',
        ),
        ['2026-12-25', '2027-01-04', '2027-01-14'],
      );
    });
  });

  group('yearly', () {
    test('repeats on the same day', () {
      expect(
        dates(
          RecurrenceRule.forFrequency(CommitmentFrequency.yearly),
          '2026-06-15',
          '2029-01-01',
        ),
        ['2026-06-15', '2027-06-15', '2028-06-15'],
      );
    });

    test('29 February falls on 28 February in common years', () {
      expect(
        dates(
          RecurrenceRule.forFrequency(CommitmentFrequency.yearly),
          '2028-02-29',
          '2032-12-31',
        ),
        ['2028-02-29', '2029-02-28', '2030-02-28', '2031-02-28', '2032-02-29'],
      );
    });
  });

  group('limits', () {
    test('one time gives just the start date', () {
      expect(
        dates(const RecurrenceRule.oneTime(), '2026-12-25', '2030-01-01'),
        ['2026-12-25'],
      );
    });

    test('one time outside the window gives nothing', () {
      expect(
        dates(const RecurrenceRule.oneTime(), '2026-12-25', '2026-12-01'),
        isEmpty,
      );
    });

    test('stops after the occurrence count', () {
      expect(
        dates(
          RecurrenceRule.forFrequency(
            CommitmentFrequency.monthly,
            occurrenceCount: 3,
          ),
          '2026-01-10',
          '2030-01-01',
        ),
        ['2026-01-10', '2026-02-10', '2026-03-10'],
      );
    });

    test('the count runs from the start, not from the window', () {
      final rule = RecurrenceRule.forFrequency(
        CommitmentFrequency.monthly,
        occurrenceCount: 3,
      );
      expect(
        dates(rule, '2026-01-10', '2030-01-01', from: '2026-03-01'),
        ['2026-03-10'],
      );
      expect(
        dates(rule, '2026-01-10', '2030-01-01', from: '2026-06-01'),
        isEmpty,
      );
    });

    test('stops on the until date, inclusive', () {
      expect(
        dates(
          RecurrenceRule.forFrequency(
            CommitmentFrequency.monthly,
            until: DateTime(2026, 3, 10),
          ),
          '2026-01-10',
          '2030-01-01',
        ),
        ['2026-01-10', '2026-02-10', '2026-03-10'],
      );
    });

    test('a custom frequency needs its own rule', () {
      expect(
        () => RecurrenceRule.forFrequency(CommitmentFrequency.custom),
        throwsArgumentError,
      );
      const custom = RecurrenceRule(unit: RecurrenceUnit.monthly, interval: 2);
      expect(
        RecurrenceRule.forFrequency(
          CommitmentFrequency.custom,
          custom: custom,
        ),
        custom,
      );
    });
  });

  group('window planning', () {
    final rule = RecurrenceRule.forFrequency(CommitmentFrequency.monthly);

    test('generates up to twelve months ahead', () {
      final missing = missingScheduleDates(
        rule,
        start: DateTime(2026, 12, 5),
        today: DateTime(2026, 12, 20),
        existing: {},
      );
      expect(formatIsoDate(missing.first), '2026-12-05');
      expect(formatIsoDate(missing.last), '2027-12-05');
      expect(missing, hasLength(13));
    });

    test('is idempotent: existing rows are not returned again', () {
      final first = missingScheduleDates(
        rule,
        start: DateTime(2026, 12, 5),
        today: DateTime(2026, 12, 20),
        existing: {},
      );
      final again = missingScheduleDates(
        rule,
        start: DateTime(2026, 12, 5),
        today: DateTime(2026, 12, 20),
        existing: {for (final d in first) formatIsoDate(d)},
      );
      expect(again, isEmpty);
    });

    test('later runs add only the newly reachable dates', () {
      final existing = {
        for (final d in missingScheduleDates(
          rule,
          start: DateTime(2026, 12, 5),
          today: DateTime(2026, 12, 20),
          existing: {},
        ))
          formatIsoDate(d),
      };
      final later = missingScheduleDates(
        rule,
        start: DateTime(2026, 12, 5),
        today: DateTime(2027, 2, 1),
        existing: existing,
      );
      expect(later.map(formatIsoDate), ['2028-01-05']);
    });

    test('a commitment end date caps the window', () {
      final missing = missingScheduleDates(
        rule,
        start: DateTime(2026, 12, 5),
        today: DateTime(2026, 12, 20),
        existing: {},
        end: DateTime(2027, 2, 28),
      );
      expect(missing.map(formatIsoDate), [
        '2026-12-05',
        '2027-01-05',
        '2027-02-05',
      ]);
    });

    test('addMonthsClamped keeps within the month', () {
      expect(addMonthsClamped(DateTime(2026, 8, 31), 6), DateTime(2027, 2, 28));
      expect(
          addMonthsClamped(DateTime(2026, 1, 31), -2), DateTime(2025, 11, 30));
    });
  });
}
