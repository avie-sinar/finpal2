import 'package:finance_planner/core/money/money_math.dart';

/// Number of decimal places for each supported currency's minor unit.
const Map<String, int> _currencyExponents = {
  // No minor unit.
  'JPY': 0,
  'KRW': 0,
  'VND': 0,
  // Three decimal places.
  'KWD': 3,
  'BHD': 3,
  'OMR': 3,
  // Every other supported currency uses two (see the default below).
};

/// Decimal places used by [currencyCode]; defaults to 2 for unknown codes.
int currencyExponent(String currencyCode) =>
    _currencyExponents[currencyCode] ?? 2;

/// An amount of money held as an integer number of minor units (sen for MYR).
///
/// No floating-point value is ever stored or produced. Arithmetic between
/// different currencies throws; conversion is explicit via [convertTo].
class Money implements Comparable<Money> {
  const Money(this.minorUnits, {this.currencyCode = 'MYR'});

  const Money.zero({this.currencyCode = 'MYR'}) : minorUnits = 0;

  /// Parses a decimal string such as `1,234.50`, `-12`, or `RM 8.5`.
  ///
  /// Throws [FormatException] for anything that is not a plain decimal with
  /// at most [currencyExponent] fractional digits.
  factory Money.parse(String input, {String currencyCode = 'MYR'}) {
    final exponent = currencyExponent(currencyCode);
    var text = input.trim().replaceAll(',', '').replaceAll(RegExp(r'\s'), '');
    // Drop a currency prefix such as "RM" or "$", keeping a leading minus.
    text = text.replaceFirstMapped(
      RegExp(r'^(-?)[A-Za-z$]+'),
      (match) => match.group(1)!,
    );
    final match = RegExp(r'^(-?)(\d+)(?:\.(\d+))?$').firstMatch(text);
    if (match == null) {
      throw FormatException('Not a valid amount', input);
    }
    final negative = match.group(1) == '-';
    final whole = match.group(2)!;
    final fraction = match.group(3) ?? '';
    if (fraction.length > exponent) {
      throw FormatException('Too many decimal places for $currencyCode', input);
    }
    final padded = fraction.padRight(exponent, '0');
    final minor = int.parse('$whole$padded');
    return Money(negative ? -minor : minor, currencyCode: currencyCode);
  }

  final int minorUnits;
  final String currencyCode;

  bool get isZero => minorUnits == 0;
  bool get isNegative => minorUnits < 0;

  Money operator +(Money other) {
    _requireSameCurrency(other);
    return Money(minorUnits + other.minorUnits, currencyCode: currencyCode);
  }

  Money operator -(Money other) {
    _requireSameCurrency(other);
    return Money(minorUnits - other.minorUnits, currencyCode: currencyCode);
  }

  Money operator -() => Money(-minorUnits, currencyCode: currencyCode);

  /// Multiplies by an integer factor.
  Money operator *(int factor) =>
      Money(minorUnits * factor, currencyCode: currencyCode);

  Money abs() => Money(minorUnits.abs(), currencyCode: currencyCode);

  /// Applies [basisPoints] (1% = 100), rounding half away from zero.
  Money percent(int basisPoints) => Money(
    percentOfMinor(minorUnits, basisPoints),
    currencyCode: currencyCode,
  );

  /// Splits this amount across [weights] without losing or creating a unit.
  List<Money> allocate(List<int> weights) => [
    for (final part in allocateMinor(minorUnits, weights))
      Money(part, currencyCode: currencyCode),
  ];

  /// Share of [total] represented by this amount, in basis points, rounded
  /// half away from zero. Returns 0 when [total] is zero.
  int shareOfInBasisPoints(Money total) {
    _requireSameCurrency(total);
    if (total.minorUnits == 0) return 0;
    final sign = total.minorUnits < 0 ? -1 : 1;
    return sign * roundDiv(minorUnits * 10000 * sign, total.minorUnits.abs());
  }

  /// Converts using a user-entered rate expressed in millionths
  /// (rate 4.5 is `4500000`). Result is in [target]'s minor units, so the
  /// caller supplies a rate that already accounts for differing exponents.
  Money convertTo(String target, {required int rateMicro}) {
    if (rateMicro <= 0) {
      throw ArgumentError.value(rateMicro, 'rateMicro', 'must be positive');
    }
    return Money(
      roundDiv(minorUnits * rateMicro, 1000000),
      currencyCode: target,
    );
  }

  /// Plain decimal string without symbol or grouping, e.g. `-1234.50`.
  String toDecimalString() {
    final exponent = currencyExponent(currencyCode);
    final sign = minorUnits < 0 ? '-' : '';
    final digits = minorUnits.abs().toString().padLeft(exponent + 1, '0');
    if (exponent == 0) return '$sign$digits';
    final whole = digits.substring(0, digits.length - exponent);
    final fraction = digits.substring(digits.length - exponent);
    return '$sign$whole.$fraction';
  }

  void _requireSameCurrency(Money other) {
    if (other.currencyCode != currencyCode) {
      throw ArgumentError(
        'Currency mismatch: $currencyCode vs ${other.currencyCode}',
      );
    }
  }

  @override
  int compareTo(Money other) {
    _requireSameCurrency(other);
    return minorUnits.compareTo(other.minorUnits);
  }

  bool operator <(Money other) => compareTo(other) < 0;
  bool operator <=(Money other) => compareTo(other) <= 0;
  bool operator >(Money other) => compareTo(other) > 0;
  bool operator >=(Money other) => compareTo(other) >= 0;

  @override
  bool operator ==(Object other) =>
      other is Money &&
      other.minorUnits == minorUnits &&
      other.currencyCode == currencyCode;

  @override
  int get hashCode => Object.hash(minorUnits, currencyCode);

  @override
  String toString() => 'Money($currencyCode ${toDecimalString()})';
}
