import 'package:finance_planner/features/calculators/domain/finance_math.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('simple interest', () {
    test('is principal x rate x years', () {
      // RM10,000 at 5% for 3 years.
      expect(
        simpleInterestMinor(principalMinor: 1000000, ratePa: 5, years: 3),
        150000,
      );
      expect(
        simpleInterestMinor(principalMinor: 1000000, ratePa: 5, years: 0.5),
        25000,
      );
    });
  });

  group('compound growth', () {
    test('a lump sum compounded yearly', () {
      // RM1,000 at 10% compounded yearly for 2 years = 1,210.
      final r = compoundGrowth(
        principalMinor: 100000,
        ratePa: 10,
        months: 24,
        compoundsPerYear: 1,
      );
      expect(r.balanceMinor, 121000);
      expect(r.interestMinor, 21000);
      expect(r.contributedMinor, 100000);
      expect(r.rows.length, 2);
      expect(r.rows.first.balanceMinor, 110000);
    });

    test('monthly compounding beats yearly', () {
      int at(int n) => compoundGrowth(
        principalMinor: 100000,
        ratePa: 12,
        months: 12,
        compoundsPerYear: n,
      ).balanceMinor;
      expect(at(12), 112683); // 1.01^12
      expect(at(12), greaterThan(at(1)));
      expect(at(365), greaterThan(at(12)));
    });

    test('monthly contributions are added and counted', () {
      final r = compoundGrowth(
        principalMinor: 0,
        ratePa: 0,
        months: 12,
        monthlyMinor: 10000,
      );
      expect(r.balanceMinor, 120000);
      expect(r.contributedMinor, 120000);
      expect(r.interestMinor, 0);
    });

    test('a part year gets its own row', () {
      final r = compoundGrowth(principalMinor: 100000, ratePa: 5, months: 18);
      expect(r.rows.map((x) => x.year), [1, 2]);
    });

    test('zero months returns the starting amount', () {
      final r = compoundGrowth(principalMinor: 5000, ratePa: 5, months: 0);
      expect(r.balanceMinor, 5000);
    });
  });

  group('rates', () {
    test('effective annual rate from nominal', () {
      expect(effectiveAnnualRate(12, 12), closeTo(12.6825, 0.0001));
      expect(effectiveAnnualRate(12, 1), closeTo(12, 1e-9));
    });

    test('nominal from effective is the inverse', () {
      final ear = effectiveAnnualRate(7.2, 4);
      expect(nominalFromEffectiveAnnual(ear, 4), closeTo(7.2, 1e-9));
    });

    test('flat rate to effective rate', () {
      // 3% flat over 5 years is about 5.64% EIR.
      expect(effectiveRateFromFlat(3, 60), closeTo(5.64, 0.02));
      expect(effectiveRateFromFlat(0, 60), 0);
      // A flat rate is always lower than its effective rate.
      expect(effectiveRateFromFlat(4, 84), greaterThan(4));
    });

    test('effective rate back to flat', () {
      final eir = effectiveRateFromFlat(3.2, 72);
      expect(flatRateFromEffective(eir, 72), closeTo(3.2, 1e-6));
    });

    test('annuity factor', () {
      expect(annuityFactor(0, 10), closeTo(0.1, 1e-12));
      expect(annuityFactor(0.01, 12), closeTo(0.0888488, 1e-6));
    });
  });

  group('reducing-balance loan', () {
    test('monthly payment matches the annuity formula', () {
      // RM300,000 at 4.5% over 30 years: about RM1,520.06 a month.
      final loan = calculateLoan(
        principalMinor: 30000000,
        ratePa: 4.5,
        months: 360,
      );
      expect(loan.monthlyMinor, closeTo(152006, 2));
      expect(loan.payments, 360);
      expect(loan.rows.last.balanceMinor, 0);
      expect(loan.effectiveRatePa, 4.5);
    });

    test('principal parts add up to the loan, totals are consistent', () {
      final loan = calculateLoan(
        principalMinor: 5000000,
        ratePa: 6,
        months: 60,
      );
      final principal = loan.rows.fold<int>(0, (s, r) => s + r.principalMinor);
      expect(principal, 5000000);
      expect(loan.totalPaidMinor, 5000000 + loan.totalInterestMinor);
    });

    test('a loan at 0% is paid in equal parts', () {
      final loan = calculateLoan(principalMinor: 120000, ratePa: 0, months: 12);
      expect(loan.monthlyMinor, 10000);
      expect(loan.totalInterestMinor, 0);
    });

    test('extra payments shorten the loan and save interest', () {
      final plain = calculateLoan(
        principalMinor: 20000000,
        ratePa: 4,
        months: 300,
      );
      final extra = calculateLoan(
        principalMinor: 20000000,
        ratePa: 4,
        months: 300,
        extraMonthlyMinor: 50000,
      );
      expect(extra.payments, lessThan(plain.payments));
      expect(extra.totalInterestMinor, lessThan(plain.totalInterestMinor));
      expect(extra.rows.last.balanceMinor, 0);
    });

    test('nothing to borrow gives an empty result', () {
      final loan = calculateLoan(principalMinor: 0, ratePa: 5, months: 12);
      expect(loan.rows, isEmpty);
      expect(loan.monthlyMinor, 0);
    });
  });

  group('flat-rate loan', () {
    test('interest is on the full amount for the whole term', () {
      // RM100,000, 3% flat, 5 years: interest 15,000, 60 x 1,916.67.
      final loan = calculateLoan(
        principalMinor: 10000000,
        ratePa: 3,
        months: 60,
        method: LoanMethod.flat,
      );
      expect(loan.totalInterestMinor, 1500000);
      expect(loan.totalPaidMinor, 11500000);
      expect(loan.monthlyMinor, 191667);
      expect(loan.payments, 60);
      expect(loan.rows.last.balanceMinor, 0);
      expect(loan.effectiveRatePa, closeTo(5.64, 0.02));
    });
  });

  test('loanYears groups twelve payments to a year', () {
    final loan = calculateLoan(principalMinor: 1000000, ratePa: 5, months: 30);
    final years = loanYears(loan.rows);
    expect(years.length, 3);
    expect(years.last.balanceMinor, 0);
    expect(years.fold<int>(0, (s, y) => s + y.paidMinor), loan.totalPaidMinor);
  });

  group('savings goal', () {
    test('monthly saving with no growth', () {
      expect(
        monthlySavingNeeded(
          targetMinor: 1200000,
          currentMinor: 0,
          ratePa: 0,
          months: 12,
        ),
        100000,
      );
    });

    test('growth lowers what is needed, and a reached goal needs nothing', () {
      final plain = monthlySavingNeeded(
        targetMinor: 1200000,
        currentMinor: 0,
        ratePa: 0,
        months: 12,
      );
      final grown = monthlySavingNeeded(
        targetMinor: 1200000,
        currentMinor: 0,
        ratePa: 6,
        months: 12,
      );
      expect(grown, lessThan(plain));
      expect(
        monthlySavingNeeded(
          targetMinor: 1000,
          currentMinor: 5000,
          ratePa: 3,
          months: 12,
        ),
        0,
      );
    });

    test('the saving found reaches the target', () {
      final monthly = monthlySavingNeeded(
        targetMinor: 5000000,
        currentMinor: 100000,
        ratePa: 4,
        months: 60,
      );
      final r = compoundGrowth(
        principalMinor: 100000,
        ratePa: 4,
        months: 60,
        monthlyMinor: monthly,
      );
      expect(r.balanceMinor, closeTo(5000000, 200));
    });

    test('months to goal', () {
      expect(
        monthsToGoal(
          targetMinor: 120000,
          currentMinor: 0,
          monthlyMinor: 10000,
          ratePa: 0,
        ),
        12,
      );
      expect(
        monthsToGoal(
          targetMinor: 100,
          currentMinor: 100,
          monthlyMinor: 0,
          ratePa: 0,
        ),
        0,
      );
      expect(
        monthsToGoal(
          targetMinor: 100000,
          currentMinor: 0,
          monthlyMinor: 0,
          ratePa: 0,
        ),
        isNull,
      );
    });
  });

  group('EPF contribution', () {
    test('13% employer up to RM5,000, 12% above, 11% employee', () {
      final low = epfContribution(wageMinor: 400000, age: EpfAgeGroup.below60);
      expect(low.employeeMinor, 44000);
      expect(low.employerMinor, 52000);
      expect(low.totalMinor, 96000);
      final edge = epfContribution(wageMinor: 500000, age: EpfAgeGroup.below60);
      expect(edge.employerRate, 13);
      final high = epfContribution(wageMinor: 600000, age: EpfAgeGroup.below60);
      expect(high.employerRate, 12);
      expect(high.employerMinor, 72000);
    });

    test('shares are rounded up to the next ringgit', () {
      // RM3,333.33 x 11% = 366.67 -> 367.
      final c = epfContribution(wageMinor: 333333, age: EpfAgeGroup.below60);
      expect(c.employeeMinor, 36700);
    });

    test('from 60 the employer pays 4% and the employee nothing', () {
      final c = epfContribution(wageMinor: 400000, age: EpfAgeGroup.from60);
      expect(c.employeeMinor, 0);
      expect(c.employerMinor, 16000);
    });

    test('rates can be overridden', () {
      final c = epfContribution(
        wageMinor: 400000,
        age: EpfAgeGroup.below60,
        employeeRate: 9,
        employerRate: 12,
      );
      expect(c.employeeMinor, 36000);
      expect(c.employerMinor, 48000);
    });
  });

  group('EPF projection', () {
    test('one year with no dividend adds twelve contributions', () {
      final p = projectEpf(
        currentBalanceMinor: 0,
        wageMinor: 400000,
        currentAge: 30,
        retireAge: 31,
        salaryGrowthPct: 0,
        dividendPct: 0,
      );
      expect(p.years.length, 1);
      expect(p.balanceMinor, 96000 * 12);
      expect(p.employeeMinor, 44000 * 12);
      expect(p.employerMinor, 52000 * 12);
      expect(p.dividendMinor, 0);
    });

    test('dividend is credited on the opening balance', () {
      final p = projectEpf(
        currentBalanceMinor: 10000000,
        wageMinor: 0,
        currentAge: 40,
        retireAge: 41,
        salaryGrowthPct: 0,
        dividendPct: 6,
      );
      expect(p.dividendMinor, 600000);
      expect(p.balanceMinor, 10600000);
    });

    test('salary growth and a longer horizon give a bigger balance', () {
      int final_(double growth, int retire) => projectEpf(
        currentBalanceMinor: 0,
        wageMinor: 400000,
        currentAge: 30,
        retireAge: retire,
        salaryGrowthPct: growth,
        dividendPct: 5,
      ).balanceMinor;
      expect(final_(3, 55), greaterThan(final_(0, 55)));
      expect(final_(0, 60), greaterThan(final_(0, 55)));
    });

    test('contributions drop after 60', () {
      final p = projectEpf(
        currentBalanceMinor: 0,
        wageMinor: 400000,
        currentAge: 59,
        retireAge: 61,
        salaryGrowthPct: 0,
        dividendPct: 0,
      );
      expect(p.years.first.employeeMinor, 44000 * 12);
      expect(p.years.last.employeeMinor, 0);
      expect(p.years.last.employerMinor, 16000 * 12);
    });

    test('retiring now gives an empty projection', () {
      final p = projectEpf(
        currentBalanceMinor: 5000,
        wageMinor: 400000,
        currentAge: 55,
        retireAge: 55,
        salaryGrowthPct: 0,
        dividendPct: 5,
      );
      expect(p.years, isEmpty);
      expect(p.balanceMinor, 5000);
    });
  });
}
