import 'package:finance_planner/core/money/money.dart';

/// `MYR 1,234.50`, with a leading minus for negative amounts. Used where no
/// widget formatting is available (the PDF).
String formatReportAmount(int minor, String currencyCode) {
  final plain = Money(
    minor.abs(),
    currencyCode: currencyCode,
  ).toDecimalString();
  final parts = plain.split('.');
  final whole = parts[0].replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+(?!\d))'),
    (_) => ',',
  );
  final fraction = parts.length > 1 ? '.${parts[1]}' : '';
  return '${minor < 0 ? '-' : ''}$currencyCode $whole$fraction';
}

/// A share in basis points as a percentage with one decimal, rounded down:
/// 3333 becomes `33.3%`.
String formatShare(int basisPoints) =>
    '${basisPoints ~/ 100}.${(basisPoints % 100) ~/ 10}%';

/// A signed change in basis points, rounded towards zero (`+12.5%`,
/// `-3.0%`); a dash when there is no earlier amount to compare with.
String formatChange(int? basisPoints) {
  if (basisPoints == null) return '-';
  final sign = basisPoints < 0 ? '-' : '+';
  return '$sign${formatShare(basisPoints.abs())}';
}
