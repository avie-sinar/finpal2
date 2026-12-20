import 'package:finance_planner/core/money/money_input.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('parses plain amounts into minor units', () {
    expect(parseMinorUnits('500', 'MYR'), 50000);
    expect(parseMinorUnits('1,234.50', 'MYR'), 123450);
    expect(parseMinorUnits(' 8.5 ', 'MYR'), 850);
    expect(parseMinorUnits('0', 'MYR'), 0);
  });

  test('empty, invalid and negative input is null', () {
    expect(parseMinorUnits('', 'MYR'), isNull);
    expect(parseMinorUnits('   ', 'MYR'), isNull);
    expect(parseMinorUnits('abc', 'MYR'), isNull);
    expect(parseMinorUnits('-5', 'MYR'), isNull);
    expect(parseMinorUnits('1.234', 'MYR'), isNull);
  });
}
