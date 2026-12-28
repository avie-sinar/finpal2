/// More calculators' maths: loan affordability (DSR), inflation, and the
/// costs of buying a home in Malaysia. Amounts are integer minor units
/// (sen); rates are percentages.
///
/// These are estimates. Banks, the Stamp Office and solicitors each apply
/// their own rounding and rules, and the rules change.
library;

import 'dart:math' as math;

import 'package:finance_planner/features/calculators/domain/finance_math.dart';

// ---------------------------------------------------------------------------
// Loan affordability (debt service ratio)
// ---------------------------------------------------------------------------

/// Debt service ratio (%): all monthly debt payments over monthly income.
double debtServiceRatio({
  required int incomeMinor,
  required int commitmentsMinor,
}) => incomeMinor <= 0 ? 0 : commitmentsMinor / incomeMinor * 100;

/// The biggest new monthly instalment that keeps the ratio at or under
/// [maxDsrPct], after the [commitmentsMinor] already paid each month.
int maxNewInstalmentMinor({
  required int incomeMinor,
  required int commitmentsMinor,
  required double maxDsrPct,
}) => math.max(0, (incomeMinor * maxDsrPct / 100).floor() - commitmentsMinor);

/// The loan a monthly instalment can service over [months] at [ratePa]
/// (reducing balance).
int maxLoanForInstalment({
  required int instalmentMinor,
  required double ratePa,
  required int months,
}) {
  final factor = annuityFactor(ratePa / 1200, months);
  if (factor <= 0) return 0;
  return (instalmentMinor / factor).floor();
}

// ---------------------------------------------------------------------------
// Inflation
// ---------------------------------------------------------------------------

/// What costs [amountMinor] today will cost after [years] of [inflationPct].
int futureCostMinor(int amountMinor, double inflationPct, double years) =>
    (amountMinor * math.pow(1 + inflationPct / 100, years)).round();

/// What [amountMinor] received after [years] is worth in today's money.
int todaysValueMinor(int amountMinor, double inflationPct, double years) =>
    (amountMinor / math.pow(1 + inflationPct / 100, years)).round();

/// The growth (%) of buying power after inflation.
double realReturnPct(double nominalPct, double inflationPct) =>
    ((1 + nominalPct / 100) / (1 + inflationPct / 100) - 1) * 100;

// ---------------------------------------------------------------------------
// Buying a home in Malaysia
// ---------------------------------------------------------------------------

const int _ringgit = 100;

/// Stamp duty on the transfer (MOT): 1% on the first RM100,000, 2% on the
/// next RM400,000, 3% on the next RM500,000 and 4% above RM1 million. A
/// foreign buyer of residential property pays a flat 8%.
int transferStampDutyMinor(int priceMinor, {bool foreignBuyer = false}) {
  if (priceMinor <= 0) return 0;
  if (foreignBuyer) return (priceMinor * 0.08).round();
  const bands = <(int, double)>[
    (100000 * _ringgit, 0.01),
    (400000 * _ringgit, 0.02),
    (500000 * _ringgit, 0.03),
  ];
  var left = priceMinor;
  var duty = 0.0;
  for (final (size, rate) in bands) {
    final part = math.min(left, size);
    duty += part * rate;
    left -= part;
    if (left <= 0) return duty.round();
  }
  duty += left * 0.04;
  return duty.round();
}

/// Stamp duty on the loan agreement: a flat 0.5% of the loan.
int loanStampDutyMinor(int loanMinor) =>
    loanMinor <= 0 ? 0 : (loanMinor * 0.005).round();

/// Duty on the sale and purchase agreement itself.
const int spaStampDutyMinor = 10 * _ringgit;

/// Solicitor's scale fee (Solicitors' Remuneration Order 2023) for the sale
/// and purchase agreement, on the price, or for the loan agreement, on the
/// loan: 1.25% of the first RM500,000 and 1% of the next RM7 million, with a
/// RM500 minimum. [developerPurchase] applies the discount for homes bought
/// from a housing developer.
int legalFeeMinor(int valueMinor, {bool developerPurchase = false}) {
  if (valueMinor <= 0) return 0;
  const firstBand = 500000 * _ringgit;
  const minimum = 500 * _ringgit;
  final first = math.min(valueMinor, firstBand);
  final rest = math.max(0, valueMinor - firstBand);
  final scale = math.max(minimum.toDouble(), first * 0.0125 + rest * 0.01);
  if (!developerPurchase) return scale.round();
  if (valueMinor <= 50000 * _ringgit) return minimum;
  final factor = valueMinor <= 250000 * _ringgit
      ? 0.75
      : valueMinor <= 500000 * _ringgit
      ? 0.70
      : valueMinor <= 1000000 * _ringgit
      ? 0.65
      : 0.50;
  return (scale * factor).round();
}

class PropertyCosts {
  const PropertyCosts({
    required this.transferDutyMinor,
    required this.loanDutyMinor,
    required this.spaDutyMinor,
    required this.spaLegalMinor,
    required this.loanLegalMinor,
    required this.sstMinor,
  });

  final int transferDutyMinor;
  final int loanDutyMinor;
  final int spaDutyMinor;
  final int spaLegalMinor;
  final int loanLegalMinor;

  /// Service tax on the legal fees.
  final int sstMinor;

  int get stampDutyMinor => transferDutyMinor + loanDutyMinor + spaDutyMinor;
  int get legalMinor => spaLegalMinor + loanLegalMinor + sstMinor;
  int get totalMinor => stampDutyMinor + legalMinor;
}

/// The stamp duty and legal fees of buying a home with a loan of
/// [loanMinor]. With [firstHomeExemption], a first home priced up to
/// RM500,000 pays no transfer or loan agreement duty.
PropertyCosts propertyCosts({
  required int priceMinor,
  required int loanMinor,
  bool foreignBuyer = false,
  bool firstHomeExemption = false,
  bool developerPurchase = false,
  double sstPct = 8,
}) {
  final exempt =
      firstHomeExemption && !foreignBuyer && priceMinor <= 500000 * _ringgit;
  final spaLegal = legalFeeMinor(
    priceMinor,
    developerPurchase: developerPurchase,
  );
  final loanLegal = loanMinor > 0
      ? legalFeeMinor(loanMinor, developerPurchase: developerPurchase)
      : 0;
  return PropertyCosts(
    transferDutyMinor: exempt
        ? 0
        : transferStampDutyMinor(priceMinor, foreignBuyer: foreignBuyer),
    loanDutyMinor: exempt ? 0 : loanStampDutyMinor(loanMinor),
    spaDutyMinor: spaStampDutyMinor,
    spaLegalMinor: spaLegal,
    loanLegalMinor: loanLegal,
    sstMinor: ((spaLegal + loanLegal) * sstPct / 100).round(),
  );
}
