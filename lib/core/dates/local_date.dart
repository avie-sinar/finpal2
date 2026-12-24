/// Calendar-date helpers.
///
/// A transaction's date is a calendar day with no time zone, stored as
/// `YYYY-MM-DD` text. These helpers keep every conversion in one place so no
/// screen builds or parses date strings by hand.
library;

const List<String> _monthNames = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

const List<String> _weekdayNames = [
  'Mon',
  'Tue',
  'Wed',
  'Thu',
  'Fri',
  'Sat',
  'Sun',
];

String _two(int value) => value.toString().padLeft(2, '0');

/// Drops the time of day, keeping the local calendar date.
DateTime dateOnly(DateTime date) => DateTime(date.year, date.month, date.day);

/// `2026-12-17`
String formatIsoDate(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-${_two(date.month)}-${_two(date.day)}';

/// Parses `YYYY-MM-DD`. Throws [FormatException] for anything else, including
/// impossible dates such as `2026-02-30`.
DateTime parseIsoDate(String iso) {
  final match = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(iso);
  if (match == null) {
    throw FormatException('Not an ISO date', iso);
  }
  final year = int.parse(match.group(1)!);
  final month = int.parse(match.group(2)!);
  final day = int.parse(match.group(3)!);
  final date = DateTime(year, month, day);
  if (date.year != year || date.month != month || date.day != day) {
    throw FormatException('Not a real calendar date', iso);
  }
  return date;
}

/// `2026-12`
String monthKey(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-${_two(date.month)}';

DateTime firstOfMonth(DateTime date) => DateTime(date.year, date.month);

/// The last day of the month containing [date].
DateTime lastOfMonth(DateTime date) => DateTime(date.year, date.month + 1, 0);

/// The first day of the following month (an exclusive upper bound).
DateTime firstOfNextMonth(DateTime date) => DateTime(date.year, date.month + 1);

/// `17 Dec 2026`
String formatShortDate(DateTime date) =>
    '${date.day} ${_monthNames[date.month - 1]} ${date.year}';

/// `Dec 2026`
String formatMonthYear(DateTime date) =>
    '${_monthNames[date.month - 1]} ${date.year}';

/// `Today`, `Yesterday`, or `Wed, 16 Dec 2026`.
String formatDayHeading(DateTime date, {required DateTime today}) {
  final day = dateOnly(date);
  final now = dateOnly(today);
  final difference = DateTime(
    now.year,
    now.month,
    now.day,
  ).difference(DateTime(day.year, day.month, day.day)).inDays;
  if (difference == 0) return 'Today';
  if (difference == 1) return 'Yesterday';
  return '${_weekdayNames[day.weekday - 1]}, ${formatShortDate(day)}';
}
