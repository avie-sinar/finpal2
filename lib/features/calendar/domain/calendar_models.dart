/// Domain types for the financial calendar: what happens on which day.
library;

import 'package:finance_planner/core/dates/local_date.dart';
import 'package:finance_planner/core/money/money.dart';
import 'package:finance_planner/features/commitments/domain/schedule_status.dart';
import 'package:finance_planner/features/transactions/domain/ledger_transaction.dart';

enum CalendarEventKind {
  /// An unpaid (or part-paid) due date of a commitment.
  commitmentDue,

  /// Income expected on a date and not marked received yet.
  incomeExpected,

  /// Something that really happened.
  transaction,
}

/// The three things the calendar can show or hide.
enum CalendarTrack {
  commitments('Commitments'),
  income('Income'),
  spending('Spending');

  const CalendarTrack(this.label);
  final String label;
}

class CalendarEvent {
  const CalendarEvent({
    required this.kind,
    required this.id,
    required this.refId,
    required this.date,
    required this.title,
    required this.amount,
    this.paidMinor = 0,
    this.txType,
    this.status,
    this.categoryName,
    this.categoryColor,
    this.categoryIconKey,
  });

  final CalendarEventKind kind;

  /// The row's own id (a schedule row or a transaction).
  final String id;

  /// What opens when it is tapped: the commitment, the recurring income or
  /// the transaction.
  final String refId;
  final DateTime date;
  final String title;

  /// The expected amount of a due date, or the amount of a transaction.
  final Money amount;

  /// For a commitment due date: what has been paid so far.
  final int paidMinor;
  final TxType? txType;

  /// Overdue, due today, upcoming or partly paid (due dates only).
  final ScheduleStatus? status;
  final String? categoryName;
  final int? categoryColor;
  final String? categoryIconKey;

  /// What is still to pay on a commitment due date.
  Money get outstanding => Money(
    outstandingMinor(expectedMinor: amount.minorUnits, paidMinor: paidMinor),
    currencyCode: amount.currencyCode,
  );

  /// Which filter chip controls this event. Transfers have none and are
  /// always listed.
  CalendarTrack? get track => switch (kind) {
    CalendarEventKind.commitmentDue => CalendarTrack.commitments,
    CalendarEventKind.incomeExpected => CalendarTrack.income,
    CalendarEventKind.transaction => switch (txType) {
      TxType.income => CalendarTrack.income,
      TxType.expense => CalendarTrack.spending,
      _ => null,
    },
  };
}

/// The days a month grid shows, Monday first: whole weeks, five or six of
/// them, so the neighbouring months fill the corners.
List<DateTime> calendarGridDays(DateTime month) {
  final first = firstOfMonth(month);
  final leading = first.weekday - DateTime.monday;
  final used = leading + lastOfMonth(month).day;
  final weeks = (used / 7).ceil();
  final start = DateTime(first.year, first.month, first.day - leading);
  return [
    for (var i = 0; i < weeks * 7; i++)
      DateTime(start.year, start.month, start.day + i),
  ];
}

/// Groups events by their day, each day's events in a steady order: due
/// dates, then expected income, then transactions, then by title.
Map<DateTime, List<CalendarEvent>> groupEventsByDay(
  Iterable<CalendarEvent> events,
) {
  final byDay = <DateTime, List<CalendarEvent>>{};
  for (final event in events) {
    byDay.putIfAbsent(dateOnly(event.date), () => []).add(event);
  }
  for (final list in byDay.values) {
    list.sort((a, b) {
      final byKind = a.kind.index.compareTo(b.kind.index);
      return byKind != 0
          ? byKind
          : a.title.toLowerCase().compareTo(b.title.toLowerCase());
    });
  }
  return byDay;
}
