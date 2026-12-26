import 'package:finance_planner/core/money/money.dart';

/// A currency the app can hold money in.
class CurrencyInfo {
  const CurrencyInfo(this.code, this.name);

  final String code;
  final String name;

  int get exponent => currencyExponent(code);

  /// The short symbol, or the code when there is no unambiguous one.
  String get symbol => currencySymbols[code] ?? code;
}

/// Symbols used when showing money. A currency not listed is shown by its
/// code, which is also the safest choice where several currencies share a
/// symbol (for example the krone and krona, or the rupee). Only symbols that
/// the bundled PDF fonts can draw are used.
const Map<String, String> currencySymbols = {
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
  'HKD': r'HK$',
  'TWD': r'NT$',
  'INR': '₹',
  'PHP': '₱',
  'VND': '₫',
  'NZD': r'NZ$',
  'CAD': r'C$',
  'BND': r'B$',
  'TRY': '₺',
  'ZAR': 'R',
  'BRL': r'R$',
  'MXN': r'MX$',
  'ILS': '₪',
  'RUB': '₽',
  'PLN': 'zł',
  'NGN': '₦',
};

/// Currencies offered in pickers. Exponents other than two live in
/// [currencyExponent]; symbols in [currencySymbols].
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
  CurrencyInfo('HKD', 'Hong Kong dollar'),
  CurrencyInfo('TWD', 'New Taiwan dollar'),
  CurrencyInfo('INR', 'Indian rupee'),
  CurrencyInfo('PHP', 'Philippine peso'),
  CurrencyInfo('VND', 'Vietnamese dong'),
  CurrencyInfo('BND', 'Brunei dollar'),
  CurrencyInfo('NZD', 'New Zealand dollar'),
  CurrencyInfo('CAD', 'Canadian dollar'),
  CurrencyInfo('CHF', 'Swiss franc'),
  CurrencyInfo('SEK', 'Swedish krona'),
  CurrencyInfo('NOK', 'Norwegian krone'),
  CurrencyInfo('DKK', 'Danish krone'),
  CurrencyInfo('PLN', 'Polish zloty'),
  CurrencyInfo('CZK', 'Czech koruna'),
  CurrencyInfo('HUF', 'Hungarian forint'),
  CurrencyInfo('TRY', 'Turkish lira'),
  CurrencyInfo('RUB', 'Russian rouble'),
  CurrencyInfo('ILS', 'Israeli shekel'),
  CurrencyInfo('AED', 'UAE dirham'),
  CurrencyInfo('SAR', 'Saudi riyal'),
  CurrencyInfo('QAR', 'Qatari riyal'),
  CurrencyInfo('KWD', 'Kuwaiti dinar'),
  CurrencyInfo('BHD', 'Bahraini dinar'),
  CurrencyInfo('OMR', 'Omani rial'),
  CurrencyInfo('EGP', 'Egyptian pound'),
  CurrencyInfo('ZAR', 'South African rand'),
  CurrencyInfo('NGN', 'Nigerian naira'),
  CurrencyInfo('KES', 'Kenyan shilling'),
  CurrencyInfo('BRL', 'Brazilian real'),
  CurrencyInfo('MXN', 'Mexican peso'),
  CurrencyInfo('PKR', 'Pakistani rupee'),
  CurrencyInfo('BDT', 'Bangladeshi taka'),
  CurrencyInfo('LKR', 'Sri Lankan rupee'),
  CurrencyInfo('NPR', 'Nepalese rupee'),
  CurrencyInfo('MMK', 'Myanmar kyat'),
  CurrencyInfo('KHR', 'Cambodian riel'),
  CurrencyInfo('LAK', 'Lao kip'),
];

String currencyName(String code) {
  for (final currency in supportedCurrencies) {
    if (currency.code == code) return currency.name;
  }
  return code;
}
