import 'package:finance_planner/core/money/money.dart';
import 'package:finance_planner/core/money/money_formatter.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Money.parse', () {
    test('plain, grouped and prefixed input', () {
      expect(Money.parse('8.5').minorUnits, 850);
      expect(Money.parse('1,234.50').minorUnits, 123450);
      expect(Money.parse('RM 156.80').minorUnits, 15680);
      expect(Money.parse('-12').minorUnits, -1200);
      expect(Money.parse('-RM5').minorUnits, -500);
    });

    test('currencies without decimals', () {
      expect(Money.parse('1500', currencyCode: 'JPY').minorUnits, 1500);
    });

    test('rejects too many decimals and garbage', () {
      expect(() => Money.parse('1.234'), throwsFormatException);
      expect(() => Money.parse('abc'), throwsFormatException);
      expect(() => Money.parse(''), throwsFormatException);
      expect(
        () => Money.parse('1.5', currencyCode: 'JPY'),
        throwsFormatException,
      );
    });
  });

  group('arithmetic', () {
    test('add, subtract and negate', () {
      expect(const Money(1000) + const Money(250), const Money(1250));
      expect(const Money(1000) - const Money(250), const Money(750));
      expect(-const Money(100), const Money(-100));
    });

    test('mixing currencies throws', () {
      expect(
        () => const Money(1) + const Money(1, currencyCode: 'USD'),
        throwsArgumentError,
      );
    });

    test('percent uses basis points', () {
      expect(const Money(500000).percent(2400), const Money(120000));
    });

    test('share of total in basis points', () {
      expect(
        const Money(120000).shareOfInBasisPoints(const Money(500000)),
        2400,
      );
      expect(const Money(1).shareOfInBasisPoints(const Money.zero()), 0);
    });

    test('allocate never loses a sen', () {
      final parts = const Money(100).allocate([1, 1, 1]);
      final sum = parts.fold<Money>(const Money.zero(), (a, b) => a + b);
      expect(sum, const Money(100));
    });

    test('conversion uses a user-entered rate in millionths', () {
      expect(
        const Money(
          10000,
          currencyCode: 'USD',
        ).convertTo('MYR', rateMicro: 4500000),
        const Money(45000),
      );
    });
  });

  group('toDecimalString', () {
    test('pads small amounts', () {
      expect(const Money(5).toDecimalString(), '0.05');
      expect(const Money(-5).toDecimalString(), '-0.05');
      expect(const Money(123450).toDecimalString(), '1234.50');
      expect(const Money(1500, currencyCode: 'JPY').toDecimalString(), '1500');
    });
  });

  group('MoneyFormatter', () {
    const formatter = MoneyFormatter();

    test('formats with symbol and grouping', () {
      expect(formatter.format(const Money(15680)), 'RM 156.80');
      expect(formatter.format(const Money(123456789)), 'RM 1,234,567.89');
      expect(formatter.format(const Money(-5)), '-RM 0.05');
      expect(formatter.format(const Money(0)), 'RM 0.00');
    });

    test('zero-decimal currencies', () {
      expect(
        formatter.format(const Money(1500, currencyCode: 'JPY')),
        '¥ 1,500',
      );
    });

    test('code and no-symbol styles', () {
      const code = MoneyFormatter(symbolStyle: CurrencySymbolStyle.code);
      const none = MoneyFormatter(symbolStyle: CurrencySymbolStyle.none);
      expect(code.format(const Money(100)), 'MYR 1.00');
      expect(none.format(const Money(100)), '1.00');
    });
  });
}
