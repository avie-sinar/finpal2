import 'package:finance_planner/core/money/money_math.dart';

/// Parses an item quantity such as `2`, `0.5` or `1.250` into thousandths
/// (the unit used by `transaction_items.quantity_milli`).
///
/// Throws [FormatException] for anything that is not a positive decimal with
/// at most three decimal places.
int parseQuantityMilli(String input) {
  final match = RegExp(r'^(\d+)(?:\.(\d{1,3}))?$').firstMatch(input.trim());
  if (match == null) {
    throw FormatException(
        'Enter a quantity with up to 3 decimal places', input);
  }
  final milli = int.parse(
    '${match.group(1)}${(match.group(2) ?? '').padRight(3, '0')}',
  );
  if (milli <= 0) {
    throw FormatException('The quantity must be greater than zero', input);
  }
  return milli;
}

/// `1000` becomes `1`, `500` becomes `0.5`, `2250` becomes `2.25`.
String formatQuantityMilli(int milli) {
  final whole = milli ~/ 1000;
  var fraction = (milli % 1000).toString().padLeft(3, '0');
  while (fraction.endsWith('0')) {
    fraction = fraction.substring(0, fraction.length - 1);
  }
  return fraction.isEmpty ? '$whole' : '$whole.$fraction';
}

/// Total of one item line. Thin wrapper so features do not import the math
/// file just for this.
int itemLineTotalMinor({
  required int quantityMilli,
  required int unitPriceMinor,
  required int discountMinor,
}) =>
    lineTotalMinor(
      quantityMilli: quantityMilli,
      unitPriceMinor: unitPriceMinor,
      discountMinor: discountMinor,
    );
