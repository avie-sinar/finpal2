import 'package:finance_planner/core/dates/local_date.dart';

/// The base unit of a recurrence rule (`recurrence_rules.base_unit`).
enum RecurrenceUnit {
  oneTime('one_time'),
  daily('daily'),
  weekly('weekly'),
  monthly('monthly'),
  yearly('yearly');

  const RecurrenceUnit(this.dbName);
  final String dbName;

  static RecurrenceUnit fromDb(String name) => RecurrenceUnit.values.firstWhere(
        (u) => u.dbName == name,
        orElse: () => throw FormatException('Unknown recurrence unit', name),
      );
}

/// The label shown for a commitment's frequency (`commitments.frequency`).
/// The rule is what drives the schedule; this is presentation only.
enum CommitmentFrequency {
  oneTime('one_time', 'One time'),
  weekly('weekly', 'Weekly'),
  biweekly('biweekly', 'Every 2 weeks'),
  monthly('monthly', 'Monthly'),
  quarterly('quarterly', 'Every 3 months'),
  halfYearly('half_yearly', 'Every 6 months'),
  yearly('yearly', 'Yearly'),
  custom('custom', 'Custom');

  const CommitmentFrequency(this.dbName, this.label);
  final String dbName;
  final String label;

  static CommitmentFrequency fromDb(String name) =>
      CommitmentFrequency.values.firstWhere(
        (f) => f.dbName == name,
        orElse: () => CommitmentFrequency.custom,
      );
}

/// "Every [interval] [unit]s", with optional anchors and an optional end.
///
/// * `monthly` / `yearly`: the day of the month is [byMonthDay], or the start
///   date's day. A day that does not exist in a month (31 in February, 29
///   February in a common year) becomes that month's last day, and the
///   original day is kept for later months.
/// * `weekly`: the weekday is [byWeekday] (1 = Monday .. 7 = Sunday, as in
///   [DateTime.weekday]), or the start date's weekday.
/// * The rule ends after [occurrenceCount] dates or on [untilDate]
///   (inclusive), whichever comes first.
class RecurrenceRule {
  const RecurrenceRule({
    required this.unit,
    this.interval = 1,
    this.byMonthDay,
    this.byWeekday,
    this.occurrenceCount,
    this.untilDate,
  })  : assert(interval >= 1, 'interval must be at least 1'),
        assert(
          byMonthDay == null || (byMonthDay >= 1 && byMonthDay <= 31),
          'byMonthDay must be 1..31',
        ),
        assert(
          byWeekday == null || (byWeekday >= 1 && byWeekday <= 7),
          'byWeekday must be 1..7',
        ),
        assert(
          occurrenceCount == null || occurrenceCount >= 1,
          'occurrenceCount must be at least 1',
        );

  const RecurrenceRule.oneTime() : this(unit: RecurrenceUnit.oneTime);

  /// The rule behind a preset [frequency]. [custom] is used only for
  /// [CommitmentFrequency.custom]. [dueDay] anchors monthly-style rules.
  factory RecurrenceRule.forFrequency(
    CommitmentFrequency frequency, {
    int? dueDay,
    RecurrenceRule? custom,
    int? occurrenceCount,
    DateTime? until,
  }) {
    final untilDate = until == null ? null : formatIsoDate(until);
    RecurrenceRule make(RecurrenceUnit unit, int interval) => RecurrenceRule(
          unit: unit,
          interval: interval,
          byMonthDay:
              unit == RecurrenceUnit.monthly || unit == RecurrenceUnit.yearly
                  ? dueDay
                  : null,
          occurrenceCount: occurrenceCount,
          untilDate: untilDate,
        );
    return switch (frequency) {
      CommitmentFrequency.oneTime => const RecurrenceRule.oneTime(),
      CommitmentFrequency.weekly => make(RecurrenceUnit.weekly, 1),
      CommitmentFrequency.biweekly => make(RecurrenceUnit.weekly, 2),
      CommitmentFrequency.monthly => make(RecurrenceUnit.monthly, 1),
      CommitmentFrequency.quarterly => make(RecurrenceUnit.monthly, 3),
      CommitmentFrequency.halfYearly => make(RecurrenceUnit.monthly, 6),
      CommitmentFrequency.yearly => make(RecurrenceUnit.yearly, 1),
      CommitmentFrequency.custom => custom ??
          (throw ArgumentError('A custom frequency needs its own rule')),
    };
  }

  final RecurrenceUnit unit;
  final int interval;
  final int? byMonthDay;
  final int? byWeekday;
  final int? occurrenceCount;

  /// `YYYY-MM-DD`, inclusive.
  final String? untilDate;

  @override
  bool operator ==(Object other) =>
      other is RecurrenceRule &&
      other.unit == unit &&
      other.interval == interval &&
      other.byMonthDay == byMonthDay &&
      other.byWeekday == byWeekday &&
      other.occurrenceCount == occurrenceCount &&
      other.untilDate == untilDate;

  @override
  int get hashCode => Object.hash(
        unit,
        interval,
        byMonthDay,
        byWeekday,
        occurrenceCount,
        untilDate,
      );
}

/// Adds [months] to [date], clamping the day to the target month's length.
DateTime addMonthsClamped(DateTime date, int months) {
  final index = date.year * 12 + (date.month - 1) + months;
  final year = index ~/ 12;
  final month = index % 12 + 1;
  final last = DateTime(year, month + 1, 0).day;
  return DateTime(year, month, date.day > last ? last : date.day);
}

/// Expands recurrence rules into due dates. Pure: no clock, no storage.
class RecurrenceService {
  const RecurrenceService();

  /// Hard stop so a bad rule can never loop forever.
  static const _maxSteps = 5000;

  /// The due dates of [rule] that fall in `[from, to]` (inclusive), in order.
  ///
  /// The first date is on or after [start]. [occurrenceCount] counts dates
  /// from [start], not from [from], so a window further on cannot resurrect
  /// an ended series. [from] defaults to [start].
  List<DateTime> expand(
    RecurrenceRule rule, {
    required DateTime start,
    required DateTime to,
    DateTime? from,
  }) {
    final first = dateOnly(start);
    final lower = dateOnly(from ?? start);
    var upper = dateOnly(to);
    final until = rule.untilDate == null ? null : parseIsoDate(rule.untilDate!);
    if (until != null && until.isBefore(upper)) upper = until;

    final result = <DateTime>[];
    var emitted = 0;
    for (var step = 0; step < _maxSteps; step++) {
      final date = _nth(rule, first, step);
      if (date == null) break;
      if (date.isAfter(upper)) break;
      if (date.isBefore(first)) continue;
      emitted++;
      if (!date.isBefore(lower)) result.add(date);
      if (rule.occurrenceCount != null && emitted >= rule.occurrenceCount!) {
        break;
      }
    }
    return result;
  }

  /// The date of step [step] (0-based), or null when the series has no more.
  DateTime? _nth(RecurrenceRule rule, DateTime start, int step) {
    switch (rule.unit) {
      case RecurrenceUnit.oneTime:
        return step == 0 ? start : null;
      case RecurrenceUnit.daily:
        return DateTime(
          start.year,
          start.month,
          start.day + step * rule.interval,
        );
      case RecurrenceUnit.weekly:
        final weekday = rule.byWeekday ?? start.weekday;
        final shift = (weekday - start.weekday + 7) % 7;
        return DateTime(
          start.year,
          start.month,
          start.day + shift + step * 7 * rule.interval,
        );
      case RecurrenceUnit.monthly:
        return _anchored(
          start,
          rule.byMonthDay ?? start.day,
          step * rule.interval,
        );
      case RecurrenceUnit.yearly:
        return _anchored(
          start,
          rule.byMonthDay ?? start.day,
          step * rule.interval * 12,
        );
    }
  }

  DateTime _anchored(DateTime start, int day, int monthsAhead) {
    final index = start.year * 12 + (start.month - 1) + monthsAhead;
    final year = index ~/ 12;
    final month = index % 12 + 1;
    final last = DateTime(year, month + 1, 0).day;
    return DateTime(year, month, day > last ? last : day);
  }
}

/// The last day schedule rows are generated for: [months] after [today].
DateTime scheduleHorizon(DateTime today, {int months = 12}) =>
    addMonthsClamped(dateOnly(today), months);

/// The due dates that still need a schedule row: those in the rolling window
/// that [existing] (`YYYY-MM-DD` strings) does not already hold. Running it
/// again after the rows are inserted returns an empty list.
List<DateTime> missingScheduleDates(
  RecurrenceRule rule, {
  required DateTime start,
  required DateTime today,
  required Set<String> existing,
  DateTime? end,
  int months = 12,
}) {
  var to = scheduleHorizon(today, months: months);
  if (end != null && dateOnly(end).isBefore(to)) to = dateOnly(end);
  return [
    for (final date in const RecurrenceService().expand(
      rule,
      start: start,
      to: to,
    ))
      if (!existing.contains(formatIsoDate(date))) date,
  ];
}
