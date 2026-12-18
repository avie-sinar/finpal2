import 'package:finance_planner/core/money/exchange_rate.dart';
import 'package:finance_planner/core/money/money.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('parseExchangeRateMicro', () {
    test('same exponent keeps the typed rate', () {
      expect(
        parseExchangeRateMicro('4.45', from: 'USD', to: 'MYR'),
        4450000,
      );
      expect(
        parseExchangeRateMicro('1,000.5', from: 'USD', to: 'IDR'),
        1000500000,
      );
    });

    test('currencies without decimals are scaled to minor units', () {
      // 1 JPY = 0.03 MYR = 3 sen per yen.
      expect(
        parseExchangeRateMicro('0.03', from: 'JPY', to: 'MYR'),
        3000000,
      );
      // 1 MYR = 33.3 JPY = 0.333 yen per sen.
      expect(
        parseExchangeRateMicro('33.3', from: 'MYR', to: 'JPY'),
        333000,
      );
    });

    test('rejects anything but a positive decimal', () {
      for (final bad in ['', 'abc', '0', '0.000000', '1.1234567', '-2']) {
        expect(
          () => parseExchangeRateMicro(bad, from: 'USD', to: 'MYR'),
          throwsFormatException,
          reason: bad,
        );
      }
    });
  });

  test('formatExchangeRate is the inverse of parsing', () {
    expect(formatExchangeRate(4450000, from: 'USD', to: 'MYR'), '4.45');
    expect(formatExchangeRate(1000000, from: 'USD', to: 'MYR'), '1.00');
    expect(formatExchangeRate(3000000, from: 'JPY', to: 'MYR'), '0.03');
    expect(formatExchangeRate(333000, from: 'MYR', to: 'JPY'), '33.30');
  });

  test('a parsed rate converts money correctly', () {
    final rate = parseExchangeRateMicro('4.45', from: 'USD', to: 'MYR');
    final usd = Money(1000, currencyCode: 'USD');
    expect(usd.convertTo('MYR', rateMicro: rate).minorUnits, 4450);

    final yenRate = parseExchangeRateMicro('0.03', from: 'JPY', to: 'MYR');
    final yen = Money(1000, currencyCode: 'JPY');
    // 1000 yen at 0.03 MYR is RM 30.00.
    expect(yen.convertTo('MYR', rateMicro: yenRate).minorUnits, 3000);
  });
}
