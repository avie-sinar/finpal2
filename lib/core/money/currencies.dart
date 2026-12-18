import 'package:finance_planner/core/money/money.dart';

/// A currency the app can hold money in.
class CurrencyInfo {
  const CurrencyInfo(this.code, this.name);

  final String code;
  final String name;

  int get exponent => currencyExponent(code);
}

/// Currencies offered in pickers. Must stay in step with the exponents known
/// to [currencyExponent] and the symbols known to the money formatter.
const List<CurrencyInfo> supportedCurrencies = [
  CurrencyInfo('MYR', 'Malaysian ringgit'),
  CurrencyInfo('SGD', 'Singapore dollar'),
  CurrencyInfo('USD', 'US dollar'),
  CurrencyInfo('EUR', 'Euro'),
  CurrencyInfo('GBP', 'Pound sterling'),
  CurrencyInfo('AUD', 'Australian dollar'),
  CurrencyInfo('THB', 'Thai baht'),
  CurrencyInfo('IDR', 'Indonesian rupiah'),
  CurrencyInfo('CNY', 'Chinese yuan'),
  CurrencyInfo('JPY', 'Japanese yen'),
  CurrencyInfo('KRW', 'South Korean won'),
];

String currencyName(String code) {
  for (final currency in supportedCurrencies) {
    if (currency.code == code) return currency.name;
  }
  return code;
}
