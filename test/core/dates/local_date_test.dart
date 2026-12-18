import 'package:finance_planner/core/dates/local_date.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('formats and parses ISO dates', () {
    expect(formatIsoDate(DateTime(2026, 3, 7)), '2026-03-07');
    expect(parseIsoDate('2026-03-07'), DateTime(2026, 3, 7));
  });

  test('rejects text that is not a real date', () {
    expect(() => parseIsoDate('2026-02-30'), throwsFormatException);
    expect(() => parseIsoDate('2026-2-3'), throwsFormatException);
    expect(() => parseIsoDate('today'), throwsFormatException);
  });

  test('month helpers handle year ends and leap years', () {
    expect(firstOfMonth(DateTime(2026, 12, 17)), DateTime(2026, 12));
    expect(firstOfNextMonth(DateTime(2026, 12, 17)), DateTime(2027));
    expect(lastOfMonth(DateTime(2028, 2, 10)), DateTime(2028, 2, 29));
    expect(lastOfMonth(DateTime(2026, 2, 10)), DateTime(2026, 2, 28));
    expect(monthKey(DateTime(2026, 3, 1)), '2026-03');
  });

  test('day headings name today and yesterday', () {
    final today = DateTime(2026, 12, 17, 15, 30);
    expect(formatDayHeading(DateTime(2026, 12, 17), today: today), 'Today');
    expect(
      formatDayHeading(DateTime(2026, 12, 16), today: today),
      'Yesterday',
    );
    expect(
      formatDayHeading(DateTime(2026, 12, 14), today: today),
      'Mon, 14 Dec 2026',
    );
  });
}
