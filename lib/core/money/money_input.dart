import 'package:finance_planner/core/money/money.dart';

/// Parses what the user typed into minor units of [currencyCode].
///
/// Returns null for empty text, anything that is not a plain amount, and
/// negative amounts. Callers show their own message.
int? parseMinorUnits(String text, String currencyCode) {
  if (text.trim().isEmpty) return null;
  try {
    final money = Money.parse(text, currencyCode: currencyCode);
    return money.minorUnits < 0 ? null : money.minorUnits;
  } on FormatException {
    return null;
  }
}
