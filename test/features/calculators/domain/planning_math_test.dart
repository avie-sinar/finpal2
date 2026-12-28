import 'package:finance_planner/features/calculators/domain/planning_math.dart';
import 'package:flutter_test/flutter_test.dart';

int rm(int ringgit) => ringgit * 100;

void main() {
  group('debt service ratio', () {
    test('is commitments over income', () {
      expect(
        debtServiceRatio(incomeMinor: rm(4000), commitmentsMinor: rm(1600)),
        40,
      );
      expect(debtServiceRatio(incomeMinor: 0, commitmentsMinor: 100), 0);
    });

    test('the biggest new instalment leaves the ratio at the limit', () {
      expect(
        maxNewInstalmentMinor(
          incomeMinor: rm(5000),
          commitmentsMinor: rm(1000),
          maxDsrPct: 70,
        ),
        rm(2500),
      );
      expect(
        maxNewInstalmentMinor(
          incomeMinor: rm(5000),
          commitmentsMinor: rm(4000),
          maxDsrPct: 70,
        ),
        0,
      );
    });

    test('a loan found from an instalment costs about that instalment', () {
      final loan = maxLoanForInstalment(
        instalmentMinor: rm(2000),
        ratePa: 4.5,
        months: 360,
      );
      // About RM394,700 at RM2,000 a month.
      expect(loan, closeTo(rm(394700), rm(100)));
    });
  });

  group('inflation', () {
    test('costs grow and buying power shrinks', () {
      expect(futureCostMinor(rm(100), 3, 1), rm(103));
      expect(futureCostMinor(rm(100), 0, 10), rm(100));
      expect(todaysValueMinor(rm(103), 3, 1), rm(100));
      expect(todaysValueMinor(rm(1000), 3, 10), lessThan(rm(1000)));
    });

    test('real return', () {
      expect(realReturnPct(5, 3), closeTo(1.9417, 0.001));
      expect(realReturnPct(3, 3), closeTo(0, 1e-12));
    });
  });

  group('transfer stamp duty', () {
    test('tiers add up', () {
      expect(transferStampDutyMinor(rm(100000)), rm(1000));
      expect(transferStampDutyMinor(rm(500000)), rm(9000));
      expect(transferStampDutyMinor(rm(800000)), rm(18000));
      expect(transferStampDutyMinor(rm(1000000)), rm(24000));
      expect(transferStampDutyMinor(rm(1200000)), rm(32000));
    });

    test('a foreign buyer pays a flat 8%', () {
      expect(transferStampDutyMinor(rm(500000), foreignBuyer: true), rm(40000));
    });

    test('nothing for no price', () {
      expect(transferStampDutyMinor(0), 0);
    });
  });

  test('loan stamp duty is 0.5%', () {
    expect(loanStampDutyMinor(rm(450000)), rm(2250));
    expect(loanStampDutyMinor(0), 0);
  });

  group('legal fees', () {
    test('scale fee on the first RM500,000 and the rest', () {
      expect(legalFeeMinor(rm(300000)), rm(3750));
      expect(legalFeeMinor(rm(500000)), rm(6250));
      expect(legalFeeMinor(rm(1000000)), rm(11250));
    });

    test('there is a RM500 minimum', () {
      expect(legalFeeMinor(rm(10000)), rm(500));
    });

    test('a developer purchase gets the discount', () {
      expect(
        legalFeeMinor(rm(500000), developerPurchase: true),
        (rm(6250) * 0.70).round(),
      );
      expect(legalFeeMinor(rm(40000), developerPurchase: true), rm(500));
    });
  });

  group('property costs', () {
    test('adds duty, legal fees and SST', () {
      final c = propertyCosts(priceMinor: rm(500000), loanMinor: rm(450000));
      expect(c.transferDutyMinor, rm(9000));
      expect(c.loanDutyMinor, rm(2250));
      expect(c.spaDutyMinor, rm(10));
      expect(c.spaLegalMinor, rm(6250));
      expect(c.loanLegalMinor, legalFeeMinor(rm(450000)));
      expect(c.sstMinor, ((c.spaLegalMinor + c.loanLegalMinor) * 0.08).round());
      expect(c.totalMinor, c.stampDutyMinor + c.legalMinor);
    });

    test('the first-home exemption removes transfer and loan duty', () {
      final c = propertyCosts(
        priceMinor: rm(450000),
        loanMinor: rm(400000),
        firstHomeExemption: true,
      );
      expect(c.transferDutyMinor, 0);
      expect(c.loanDutyMinor, 0);
      expect(c.spaDutyMinor, rm(10));
    });

    test('the exemption does not apply above RM500,000 or to foreigners', () {
      final high = propertyCosts(
        priceMinor: rm(600000),
        loanMinor: rm(500000),
        firstHomeExemption: true,
      );
      expect(high.transferDutyMinor, greaterThan(0));
      final foreign = propertyCosts(
        priceMinor: rm(400000),
        loanMinor: rm(300000),
        firstHomeExemption: true,
        foreignBuyer: true,
      );
      expect(foreign.transferDutyMinor, rm(32000));
    });

    test('no loan means no loan fees', () {
      final c = propertyCosts(priceMinor: rm(500000), loanMinor: 0);
      expect(c.loanDutyMinor, 0);
      expect(c.loanLegalMinor, 0);
    });
  });
}
