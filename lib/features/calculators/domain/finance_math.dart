/// Pure money maths for the calculators. Amounts are integer minor units
/// (sen, cents); rates are percentages per year (`5.5` means 5.5% p.a.).
///
/// Everything here is an estimate for planning, not a bank's or EPF's own
/// figure: lenders round and time their charges in their own ways.
library;

import 'dart:math' as math;

int _round(double value) => value.round();

// ---------------------------------------------------------------------------
// Simple and compound interest
// ---------------------------------------------------------------------------

/// Interest on [principalMinor] at a flat [ratePa] over [years], not
/// compounded.
int simpleInterestMinor({
  required int principalMinor,
  required double ratePa,
  required double years,
}) => _round(principalMinor * ratePa / 100 * years);

/// One year (or the last part of one) of a growth table.
class GrowthRow {
  const GrowthRow({
    required this.year,
    required this.contributedMinor,
    required this.interestMinor,
    required this.balanceMinor,
  });

  /// 1-based year; a final part-year keeps the next number.
  final int year;

  /// Everything put in so far, the starting amount included.
  final int contributedMinor;

  /// Interest earned so far.
  final int interestMinor;
  final int balanceMinor;
}

class GrowthResult {
  const GrowthResult({required this.rows, required this.months});

  final List<GrowthRow> rows;
  final int months;

  GrowthRow get last => rows.last;
  int get balanceMinor => last.balanceMinor;
  int get contributedMinor => last.contributedMinor;
  int get interestMinor => last.interestMinor;
}

/// Growth of [principalMinor] plus [monthlyMinor] added at the end of each
/// month, over [months], with interest compounded [compoundsPerYear] times a
/// year.
GrowthResult compoundGrowth({
  required int principalMinor,
  required double ratePa,
  required int months,
  int compoundsPerYear = 12,
  int monthlyMinor = 0,
}) {
  final growth = _monthlyGrowthFactor(ratePa, compoundsPerYear);
  var balance = principalMinor.toDouble();
  var contributed = principalMinor.toDouble();
  final rows = <GrowthRow>[];
  for (var m = 1; m <= months; m++) {
    balance = balance * growth + monthlyMinor;
    contributed += monthlyMinor;
    if (m % 12 == 0 || m == months) {
      rows.add(
        GrowthRow(
          year: (m + 11) ~/ 12,
          contributedMinor: _round(contributed),
          interestMinor: _round(balance - contributed),
          balanceMinor: _round(balance),
        ),
      );
    }
  }
  if (rows.isEmpty) {
    rows.add(
      GrowthRow(
        year: 0,
        contributedMinor: principalMinor,
        interestMinor: 0,
        balanceMinor: principalMinor,
      ),
    );
  }
  return GrowthResult(rows: rows, months: months);
}

/// What one month multiplies a balance by, for a nominal [ratePa] compounded
/// [compoundsPerYear] times a year.
double _monthlyGrowthFactor(double ratePa, int compoundsPerYear) {
  final n = compoundsPerYear < 1 ? 1 : compoundsPerYear;
  return math.pow(1 + ratePa / 100 / n, n / 12).toDouble();
}

// ---------------------------------------------------------------------------
// Rates
// ---------------------------------------------------------------------------

/// Effective annual rate (%) of a nominal [nominalPa] compounded
/// [compoundsPerYear] times a year.
double effectiveAnnualRate(double nominalPa, int compoundsPerYear) {
  final n = compoundsPerYear < 1 ? 1 : compoundsPerYear;
  return (math.pow(1 + nominalPa / 100 / n, n) - 1) * 100;
}

/// The nominal rate (%) that gives [effectivePa] when compounded
/// [compoundsPerYear] times a year.
double nominalFromEffectiveAnnual(double effectivePa, int compoundsPerYear) {
  final n = compoundsPerYear < 1 ? 1 : compoundsPerYear;
  return (math.pow(1 + effectivePa / 100, 1 / n) - 1) * n * 100;
}

/// Payment per 1 unit borrowed for [months] at a monthly rate (a fraction).
double annuityFactor(double monthlyRate, int months) {
  if (months <= 0) return 0;
  if (monthlyRate == 0) return 1 / months;
  return monthlyRate / (1 - math.pow(1 + monthlyRate, -months));
}

/// The effective interest rate (EIR, % p.a.) that matches a flat rate: the
/// reducing-balance rate whose monthly payment equals the flat loan's.
/// Banks quote it as twelve times the monthly rate.
double effectiveRateFromFlat(double flatPa, int months) {
  if (months <= 0 || flatPa <= 0) return 0;
  final target = (1 + flatPa / 100 * months / 12) / months;
  var low = 0.0;
  var high = 1.0; // 100% a month is far above anything real.
  for (var i = 0; i < 200; i++) {
    final mid = (low + high) / 2;
    if (annuityFactor(mid, months) < target) {
      low = mid;
    } else {
      high = mid;
    }
  }
  return (low + high) / 2 * 12 * 100;
}

/// The flat rate (% p.a.) that costs the same as [effectivePa] reducing
/// balance over [months].
double flatRateFromEffective(double effectivePa, int months) {
  if (months <= 0 || effectivePa <= 0) return 0;
  final payment = annuityFactor(effectivePa / 1200, months);
  final totalInterest = payment * months - 1;
  return totalInterest / (months / 12) * 100;
}

// ---------------------------------------------------------------------------
// Loans
// ---------------------------------------------------------------------------

enum LoanMethod {
  /// Interest on what is still owed each month (banks' "effective" rate).
  reducing('Reducing balance'),

  /// Interest on the full amount for the whole term (common on car loans).
  flat('Flat rate');

  const LoanMethod(this.label);
  final String label;
}

class LoanRow {
  const LoanRow({
    required this.month,
    required this.paymentMinor,
    required this.interestMinor,
    required this.principalMinor,
    required this.balanceMinor,
  });

  final int month;
  final int paymentMinor;
  final int interestMinor;
  final int principalMinor;
  final int balanceMinor;
}

class LoanResult {
  const LoanResult({
    required this.method,
    required this.rows,
    required this.effectiveRatePa,
  });

  final LoanMethod method;
  final List<LoanRow> rows;

  /// The reducing-balance rate this loan is equivalent to (% p.a.).
  final double effectiveRatePa;

  /// The usual monthly instalment (the last one can differ by a few sen).
  int get monthlyMinor => rows.isEmpty ? 0 : rows.first.paymentMinor;
  int get totalPaidMinor => rows.fold(0, (sum, r) => sum + r.paymentMinor);
  int get totalInterestMinor => rows.fold(0, (sum, r) => sum + r.interestMinor);

  /// How many payments it takes (fewer than the term with extra payments).
  int get payments => rows.length;
}

/// Works out a loan of [principalMinor] over [months].
///
/// With [LoanMethod.reducing], [extraMonthlyMinor] is paid on top of every
/// instalment and shortens the loan.
LoanResult calculateLoan({
  required int principalMinor,
  required double ratePa,
  required int months,
  LoanMethod method = LoanMethod.reducing,
  int extraMonthlyMinor = 0,
}) {
  if (principalMinor <= 0 || months <= 0) {
    return LoanResult(method: method, rows: const [], effectiveRatePa: 0);
  }
  return switch (method) {
    LoanMethod.reducing => _reducingLoan(
      principalMinor,
      ratePa,
      months,
      extraMonthlyMinor,
    ),
    LoanMethod.flat => _flatLoan(principalMinor, ratePa, months),
  };
}

LoanResult _reducingLoan(int principal, double ratePa, int months, int extra) {
  final r = ratePa / 1200;
  final instalment = _round(principal * annuityFactor(r, months));
  final rows = <LoanRow>[];
  var balance = principal;
  for (var m = 1; m <= months && balance > 0; m++) {
    final interest = _round(balance * r);
    var payment = instalment + extra;
    var principalPart = payment - interest;
    if (m == months || principalPart >= balance) {
      principalPart = balance;
      payment = balance + interest;
    }
    balance -= principalPart;
    rows.add(
      LoanRow(
        month: m,
        paymentMinor: payment,
        interestMinor: interest,
        principalMinor: principalPart,
        balanceMinor: balance,
      ),
    );
  }
  return LoanResult(
    method: LoanMethod.reducing,
    rows: rows,
    effectiveRatePa: ratePa,
  );
}

LoanResult _flatLoan(int principal, double ratePa, int months) {
  final totalInterest = _round(principal * ratePa / 100 * months / 12);
  final instalment = _round((principal + totalInterest) / months);
  final rows = <LoanRow>[];
  var balance = principal;
  var interestLeft = totalInterest;
  for (var m = 1; m <= months; m++) {
    final last = m == months;
    final principalPart = last ? balance : principal ~/ months;
    final interest = last ? interestLeft : instalment - principalPart;
    balance -= principalPart;
    interestLeft -= interest;
    rows.add(
      LoanRow(
        month: m,
        paymentMinor: last ? principalPart + interest : instalment,
        interestMinor: interest,
        principalMinor: principalPart,
        balanceMinor: balance,
      ),
    );
  }
  return LoanResult(
    method: LoanMethod.flat,
    rows: rows,
    effectiveRatePa: effectiveRateFromFlat(ratePa, months),
  );
}

/// One year of a loan, for the summary table.
class LoanYear {
  const LoanYear({
    required this.year,
    required this.paidMinor,
    required this.interestMinor,
    required this.principalMinor,
    required this.balanceMinor,
  });

  final int year;
  final int paidMinor;
  final int interestMinor;
  final int principalMinor;
  final int balanceMinor;
}

List<LoanYear> loanYears(List<LoanRow> rows) {
  final years = <LoanYear>[];
  for (var start = 0; start < rows.length; start += 12) {
    final chunk = rows.sublist(start, math.min(start + 12, rows.length));
    years.add(
      LoanYear(
        year: start ~/ 12 + 1,
        paidMinor: chunk.fold(0, (s, r) => s + r.paymentMinor),
        interestMinor: chunk.fold(0, (s, r) => s + r.interestMinor),
        principalMinor: chunk.fold(0, (s, r) => s + r.principalMinor),
        balanceMinor: chunk.last.balanceMinor,
      ),
    );
  }
  return years;
}

// ---------------------------------------------------------------------------
// Savings goal
// ---------------------------------------------------------------------------

/// The monthly saving that grows [currentMinor] to [targetMinor] in
/// [months] at [ratePa] (compounded monthly). Zero when it is reached
/// already.
int monthlySavingNeeded({
  required int targetMinor,
  required int currentMinor,
  required double ratePa,
  required int months,
}) {
  if (months <= 0) return math.max(0, targetMinor - currentMinor);
  final growth = _monthlyGrowthFactor(ratePa, 12);
  final grownStart = currentMinor * math.pow(growth, months);
  final gap = targetMinor - grownStart;
  if (gap <= 0) return 0;
  if (growth == 1) return _round(gap / months);
  final annuity = (math.pow(growth, months) - 1) / (growth - 1);
  return _round(gap / annuity);
}

/// How many months saving [monthlyMinor] takes to reach [targetMinor], or
/// null when it never will (within 100 years).
int? monthsToGoal({
  required int targetMinor,
  required int currentMinor,
  required int monthlyMinor,
  required double ratePa,
}) {
  if (currentMinor >= targetMinor) return 0;
  final growth = _monthlyGrowthFactor(ratePa, 12);
  var balance = currentMinor.toDouble();
  for (var m = 1; m <= 1200; m++) {
    balance = balance * growth + monthlyMinor;
    if (balance >= targetMinor) return m;
  }
  return null;
}

// ---------------------------------------------------------------------------
// EPF (Malaysia)
// ---------------------------------------------------------------------------

enum EpfAgeGroup {
  below60('Below 60'),
  from60('60 and above');

  const EpfAgeGroup(this.label);
  final String label;
}

/// Rates the calculator starts with. They can change, so the screen lets the
/// person override them.
const double epfEmployeeRateBelow60 = 11;
const double epfEmployeeRateFrom60 = 0;
const double epfEmployerRateFrom60 = 4;
const int epfEmployerThresholdMinor = 500000; // RM5,000

/// The employer's rate (%): 13% up to RM5,000 a month, 12% above it, and 4%
/// from age 60.
double epfEmployerRate(int wageMinor, EpfAgeGroup age) {
  if (age == EpfAgeGroup.from60) return epfEmployerRateFrom60;
  return wageMinor <= epfEmployerThresholdMinor ? 13 : 12;
}

double epfDefaultEmployeeRate(EpfAgeGroup age) => age == EpfAgeGroup.below60
    ? epfEmployeeRateBelow60
    : epfEmployeeRateFrom60;

class EpfContribution {
  const EpfContribution({
    required this.employeeMinor,
    required this.employerMinor,
    required this.employeeRate,
    required this.employerRate,
  });

  final int employeeMinor;
  final int employerMinor;
  final double employeeRate;
  final double employerRate;

  int get totalMinor => employeeMinor + employerMinor;
}

/// One month's contribution on [wageMinor]. Each share is rounded up to the
/// next ringgit, as EPF does. EPF's own wage-bracket table can differ from
/// this by a ringgit or two.
EpfContribution epfContribution({
  required int wageMinor,
  required EpfAgeGroup age,
  double? employeeRate,
  double? employerRate,
}) {
  final employee = employeeRate ?? epfDefaultEmployeeRate(age);
  final employer = employerRate ?? epfEmployerRate(wageMinor, age);
  int share(double rate) {
    final exact = wageMinor * rate / 100;
    final ringgit = (exact / 100 - 1e-9).ceil();
    return math.max(0, ringgit) * 100;
  }

  return EpfContribution(
    employeeMinor: share(employee),
    employerMinor: share(employer),
    employeeRate: employee,
    employerRate: employer,
  );
}

class EpfYear {
  const EpfYear({
    required this.age,
    required this.employeeMinor,
    required this.employerMinor,
    required this.dividendMinor,
    required this.balanceMinor,
  });

  /// Age at the start of the year.
  final int age;
  final int employeeMinor;
  final int employerMinor;
  final int dividendMinor;
  final int balanceMinor;
}

class EpfProjection {
  const EpfProjection({required this.years, required this.startMinor});

  final List<EpfYear> years;
  final int startMinor;

  int get balanceMinor => years.isEmpty ? startMinor : years.last.balanceMinor;
  int get employeeMinor => years.fold(0, (s, y) => s + y.employeeMinor);
  int get employerMinor => years.fold(0, (s, y) => s + y.employerMinor);
  int get dividendMinor => years.fold(0, (s, y) => s + y.dividendMinor);
}

/// Projects EPF savings from [currentAge] until [retireAge].
///
/// Each month the wage's contribution is added at the end of the month;
/// dividend accrues on the month's opening balance and is credited at the
/// year end, which is how EPF credits it. The wage grows by
/// [salaryGrowthPct] each year.
EpfProjection projectEpf({
  required int currentBalanceMinor,
  required int wageMinor,
  required int currentAge,
  required int retireAge,
  required double salaryGrowthPct,
  required double dividendPct,
  double? employeeRateBelow60,
}) {
  final years = <EpfYear>[];
  var balance = currentBalanceMinor.toDouble();
  for (var age = currentAge; age < retireAge; age++) {
    final wage = _round(
      wageMinor *
          math.pow(1 + salaryGrowthPct / 100, age - currentAge).toDouble(),
    );
    final group = age >= 60 ? EpfAgeGroup.from60 : EpfAgeGroup.below60;
    final monthly = epfContribution(
      wageMinor: wage,
      age: group,
      employeeRate: group == EpfAgeGroup.below60 ? employeeRateBelow60 : null,
    );
    var accrued = 0.0;
    for (var m = 0; m < 12; m++) {
      accrued += balance * dividendPct / 100 / 12;
      balance += monthly.totalMinor;
    }
    balance += accrued;
    years.add(
      EpfYear(
        age: age,
        employeeMinor: monthly.employeeMinor * 12,
        employerMinor: monthly.employerMinor * 12,
        dividendMinor: _round(accrued),
        balanceMinor: _round(balance),
      ),
    );
  }
  return EpfProjection(years: years, startMinor: currentBalanceMinor);
}
