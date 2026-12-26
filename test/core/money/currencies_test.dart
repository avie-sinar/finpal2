import 'package:finance_planner/core/money/currencies.dart';
import 'package:finance_planner/core/money/money.dart';
import 'package:finance_planner/core/money/money_formatter.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('every supported currency is listed once with a three-letter code', () {
    final codes = [for (final c in supportedCurrencies) c.code];
    expect(codes.toSet().length, codes.length);
    for (final c in supportedCurrencies) {
      expect(c.code, matches(RegExp(r'^[A-Z]{3}$')));
      expect(c.name, isNotEmpty);
      expect(c.symbol, isNotEmpty);
    }
    expect(codes.length, greaterThan(40));
  });

  test('decimal places follow the currency', () {
    expect(currencyExponent('MYR'), 2);
    expect(currencyExponent('JPY'), 0);
    expect(currencyExponent('VND'), 0);
    expect(currencyExponent('KWD'), 3);
  });

  test('money is formatted with its own decimals and symbol', () {
    const f = MoneyFormatter();
    expect(
      f.format(const Money(1234500, currencyCode: 'KWD')),
      'KWD 1,234.500',
    );
    expect(f.format(const Money(25000, currencyCode: 'VND')), '₫ 25,000');
    expect(f.format(const Money(12050, currencyCode: 'INR')), '₹ 120.50');
    expect(f.format(const Money(12050, currencyCode: 'MYR')), 'RM 120.50');
  });
}
