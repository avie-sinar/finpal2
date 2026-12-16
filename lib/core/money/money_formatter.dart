import 'package:finance_planner/core/money/money.dart';

/// How currency symbols are placed relative to the number.
enum CurrencySymbolStyle { symbol, code, none }

/// Formats [Money] for display using integer arithmetic only.
class MoneyFormatter {
  const MoneyFormatter({
    this.thousandsSeparator = ',',
    this.decimalSeparator = '.',
    this.symbolStyle = CurrencySymbolStyle.symbol,
  });

  final String thousandsSeparator;
  final String decimalSeparator;
  final CurrencySymbolStyle symbolStyle;

  static const Map<String, String> _symbols = {
    'MYR': 'RM',
    'SGD': r'S$',
    'USD': r'US$',
    'EUR': '€',
    'GBP': '£',
    'JPY': '¥',
    'AUD': r'A$',
    'THB': '฿',
    'IDR': 'Rp',
    'CNY': 'CN¥',
    'KRW': '₩',
  };

  String format(Money money) {
    final exponent = currencyExponent(money.currencyCode);
    final absolute = money.minorUnits.abs();
    final digits = absolute.toString().padLeft(exponent + 1, '0');
    final wholeRaw = digits.substring(0, digits.length - exponent);
    final fraction = exponent == 0 ? '' : digits.substring(wholeRaw.length);
    final whole = _group(wholeRaw);
    final number = exponent == 0 ? whole : '$whole$decimalSeparator$fraction';
    final prefix = switch (symbolStyle) {
      CurrencySymbolStyle.symbol =>
        _symbols[money.currencyCode] ?? money.currencyCode,
      CurrencySymbolStyle.code => money.currencyCode,
      CurrencySymbolStyle.none => '',
    };
    final sign = money.minorUnits < 0 ? '-' : '';
    return prefix.isEmpty ? '$sign$number' : '$sign$prefix $number';
  }

  String _group(String digits) {
    final buffer = StringBuffer();
    for (var i = 0; i < digits.length; i++) {
      if (i > 0 && (digits.length - i) % 3 == 0) {
        buffer.write(thousandsSeparator);
      }
      buffer.write(digits[i]);
    }
    return buffer.toString();
  }
}
