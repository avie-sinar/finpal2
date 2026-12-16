/// Integer-only money arithmetic. No `double` is used anywhere in this file.
library;

/// Divides [numerator] by [denominator] and rounds half away from zero.
///
/// [denominator] must be positive.
int roundDiv(int numerator, int denominator) {
  if (denominator <= 0) {
    throw ArgumentError.value(denominator, 'denominator', 'must be positive');
  }
  final quotient = numerator ~/ denominator;
  final remainder = numerator.remainder(denominator).abs();
  if (remainder * 2 >= denominator) {
    return numerator < 0 ? quotient - 1 : quotient + 1;
  }
  return quotient;
}

/// Total of one receipt line, in minor units.
///
/// [quantityMilli] is the quantity in thousandths (2 units = 2000,
/// 0.5 kg = 500). The result is `round(quantity * unitPrice) - discount`.
int lineTotalMinor({
  required int quantityMilli,
  required int unitPriceMinor,
  int discountMinor = 0,
}) {
  return roundDiv(quantityMilli * unitPriceMinor, 1000) - discountMinor;
}

/// Applies [basisPoints] (1% = 100) to [amountMinor], rounding half away
/// from zero.
int percentOfMinor(int amountMinor, int basisPoints) {
  return roundDiv(amountMinor * basisPoints, 10000);
}

/// Malaysian cash rounding: the difference needed to move [totalSen] to the
/// nearest multiple of 5 sen (0.01 and 0.02 round down, 0.03 and 0.04 round
/// up). The result is in the range -2..2 and is what a receipt prints as its
/// rounding line.
int malaysianCashRoundingAdjustment(int totalSen) {
  final lastDigit = totalSen.abs() % 5;
  final adjustmentMagnitude = lastDigit <= 2 ? -lastDigit : 5 - lastDigit;
  return totalSen < 0 ? -adjustmentMagnitude : adjustmentMagnitude;
}

/// Splits [totalMinor] across [weights] so the parts always add up to
/// [totalMinor] exactly. Remainder units go to the largest fractional shares
/// first (largest remainder method). Weights must be non-negative and sum
/// to more than zero.
List<int> allocateMinor(int totalMinor, List<int> weights) {
  if (weights.isEmpty) {
    throw ArgumentError('weights must not be empty');
  }
  if (weights.any((w) => w < 0)) {
    throw ArgumentError('weights must not be negative');
  }
  final weightSum = weights.fold<int>(0, (a, b) => a + b);
  if (weightSum <= 0) {
    throw ArgumentError('weights must sum to more than zero');
  }
  final sign = totalMinor < 0 ? -1 : 1;
  final magnitude = totalMinor.abs();
  final shares = <int>[];
  final remainders = <int>[];
  for (final w in weights) {
    shares.add(magnitude * w ~/ weightSum);
    remainders.add(magnitude * w % weightSum);
  }
  var leftover = magnitude - shares.fold<int>(0, (a, b) => a + b);
  final order = List<int>.generate(weights.length, (i) => i)
    ..sort((a, b) {
      final byRemainder = remainders[b].compareTo(remainders[a]);
      return byRemainder != 0 ? byRemainder : a.compareTo(b);
    });
  for (final index in order) {
    if (leftover == 0) break;
    shares[index] += 1;
    leftover -= 1;
  }
  return [for (final s in shares) s * sign];
}
