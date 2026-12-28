import 'package:finance_planner/core/money/money.dart';
import 'package:finance_planner/features/calendar/domain/calendar_models.dart';
import 'package:finance_planner/features/transactions/domain/ledger_transaction.dart';
import 'package:flutter_test/flutter_test.dart';

CalendarEvent event(
  String title, {
  CalendarEventKind kind = CalendarEventKind.transaction,
  TxType? type = TxType.expense,
  int day = 10,
}) => CalendarEvent(
  kind: kind,
  id: title,
  refId: title,
  date: DateTime(2026, 12, day),
  title: title,
  amount: const Money(1000, currencyCode: 'MYR'),
  txType: type,
);

void main() {
  group('calendarGridDays', () {
    test('starts on a Monday and covers whole weeks', () {
      // December 2026 starts on a Tuesday and has 31 days: 5 weeks.
      final days = calendarGridDays(DateTime(2026, 12, 15));
      expect(days.length, 35);
      expect(days.first, DateTime(2026, 11, 30));
      expect(days.first.weekday, DateTime.monday);
      expect(days.last, DateTime(2027, 1, 3));
    });

    test('a month starting on Monday has no leading days', () {
      // June 2026 starts on a Monday and has 30 days.
      final days = calendarGridDays(DateTime(2026, 6, 1));
      expect(days.first, DateTime(2026, 6, 1));
      expect(days.length, 35);
    });

    test('needs six weeks when the month is long and starts late', () {
      // August 2026 starts on a Saturday and has 31 days.
      final days = calendarGridDays(DateTime(2026, 8, 1));
      expect(days.length, 42);
      expect(days.first, DateTime(2026, 7, 27));
    });

    test('February of a Monday start fits in four weeks', () {
      // February 2027 starts on a Monday and has 28 days.
      final days = calendarGridDays(DateTime(2027, 2, 1));
      expect(days.length, 28);
    });
  });

  group('groupEventsByDay', () {
    test('groups by day and orders by kind, then title', () {
      final grouped = groupEventsByDay([
        event('Zebra'),
        event('apple'),
        event('Rent', kind: CalendarEventKind.commitmentDue, type: null),
        event('Pay', kind: CalendarEventKind.incomeExpected, type: null),
        event('Other', day: 11),
      ]);
      expect(grouped.keys.length, 2);
      final tenth = grouped[DateTime(2026, 12, 10)]!;
      expect(tenth.map((e) => e.title), ['Rent', 'Pay', 'apple', 'Zebra']);
    });
  });

  group('track', () {
    test('maps each event to its filter chip', () {
      expect(
        event('a', kind: CalendarEventKind.commitmentDue, type: null).track,
        CalendarTrack.commitments,
      );
      expect(
        event('a', kind: CalendarEventKind.incomeExpected, type: null).track,
        CalendarTrack.income,
      );
      expect(event('a', type: TxType.income).track, CalendarTrack.income);
      expect(event('a').track, CalendarTrack.spending);
      expect(event('a', type: TxType.transfer).track, isNull);
    });
  });

  test('outstanding is the expected amount minus what is paid', () {
    final e = CalendarEvent(
      kind: CalendarEventKind.commitmentDue,
      id: 'a',
      refId: 'b',
      date: _d,
      title: 'Rent',
      amount: const Money(10000, currencyCode: 'MYR'),
      paidMinor: 4000,
    );
    expect(e.outstanding.minorUnits, 6000);
  });
}

final _d = DateTime(2026, 12, 1);
