import 'package:finance_planner/core/money/quantity.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('parses quantities into thousandths', () {
    expect(parseQuantityMilli('2'), 2000);
    expect(parseQuantityMilli('0.5'), 500);
    expect(parseQuantityMilli(' 1.250 '), 1250);
  });

  test('rejects zero, negatives and too many decimals', () {
    for (final bad in ['', '0', '0.000', '-1', '1.2345', 'two']) {
      expect(() => parseQuantityMilli(bad), throwsFormatException, reason: bad);
    }
  });

  test('formats thousandths without trailing zeros', () {
    expect(formatQuantityMilli(1000), '1');
    expect(formatQuantityMilli(500), '0.5');
    expect(formatQuantityMilli(2250), '2.25');
  });
}
