import 'package:finance_planner/core/money/money.dart';
import 'package:finance_planner/core/money/money_math.dart';

/// Exchange rates are typed by the user as "1 unit of [from] = X units of
/// [to]" and stored as an integer number of millionths that converts *minor
/// units to minor units*, which is what `Money.convertTo` expects. The two
/// differ only when the currencies have different decimal places (for
/// example JPY has none).
///
/// No live rates are ever fetched; every rate is entered by the user.
const int rateScale = 1000000;

int _pow10(int exponent) {
  var result = 1;
  for (var i = 0; i < exponent; i++) {
    result *= 10;
  }
  return result;
}

/// Parses text such as `4.45` into a minor-unit rate.
///
/// Throws [FormatException] if the text is not a positive decimal with at
/// most six decimal places, or is too small to represent.
int parseExchangeRateMicro(
  String input, {
  required String from,
  required String to,
}) {
  final text = input.trim().replaceAll(',', '');
  final match = RegExp(r'^(\d+)(?:\.(\d{1,6}))?$').firstMatch(text);
  if (match == null) {
    throw FormatException('Enter a rate with up to 6 decimal places', input);
  }
  final fraction = (match.group(2) ?? '').padRight(6, '0');
  final userMicro = int.parse('${match.group(1)}$fraction');
  if (userMicro <= 0) {
    throw FormatException('The rate must be greater than zero', input);
  }
  final difference = currencyExponent(to) - currencyExponent(from);
  final micro = difference >= 0
      ? userMicro * _pow10(difference)
      : roundDiv(userMicro, _pow10(-difference));
  if (micro <= 0) {
    throw FormatException('The rate is too small to store', input);
  }
  return micro;
}

/// The inverse of [parseExchangeRateMicro], for showing a stored rate.
String formatExchangeRate(
  int rateMicro, {
  required String from,
  required String to,
}) {
  final difference = currencyExponent(to) - currencyExponent(from);
  final userMicro = difference >= 0
      ? roundDiv(rateMicro, _pow10(difference))
      : rateMicro * _pow10(-difference);
  final whole = userMicro ~/ rateScale;
  var fraction = (userMicro % rateScale).toString().padLeft(6, '0');
  while (fraction.length > 2 && fraction.endsWith('0')) {
    fraction = fraction.substring(0, fraction.length - 1);
  }
  return '$whole.$fraction';
}
