import 'package:finance_planner/core/money/money_math.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('roundDiv', () {
    test('rounds half away from zero', () {
      expect(roundDiv(5, 2), 3);
      expect(roundDiv(-5, 2), -3);
      expect(roundDiv(4, 3), 1);
      expect(roundDiv(5, 3), 2);
      expect(roundDiv(-4, 3), -1);
      expect(roundDiv(0, 7), 0);
    });

    test('rejects a non-positive denominator', () {
      expect(() => roundDiv(1, 0), throwsArgumentError);
      expect(() => roundDiv(1, -1), throwsArgumentError);
    });
  });

  group('lineTotalMinor', () {
    test('whole quantities', () {
      expect(lineTotalMinor(quantityMilli: 1000, unitPriceMinor: 3500), 3500);
      expect(lineTotalMinor(quantityMilli: 2000, unitPriceMinor: 850), 1700);
    });

    test('fractional quantity rounds half up', () {
      // 0.5 x 10.01 = 5.005 -> 5.01
      expect(lineTotalMinor(quantityMilli: 500, unitPriceMinor: 1001), 501);
    });

    test('discount is subtracted after rounding', () {
      expect(
        lineTotalMinor(
          quantityMilli: 500,
          unitPriceMinor: 1001,
          discountMinor: 100,
        ),
        401,
      );
    });

    test('the Lotus example from the brief sums to RM156.80', () {
      final items = [
        lineTotalMinor(quantityMilli: 1000, unitPriceMinor: 3500),
        lineTotalMinor(quantityMilli: 2000, unitPriceMinor: 850),
        lineTotalMinor(quantityMilli: 1000, unitPriceMinor: 2400),
        lineTotalMinor(quantityMilli: 1000, unitPriceMinor: 1580),
        lineTotalMinor(quantityMilli: 1000, unitPriceMinor: 6500),
      ];
      expect(items.reduce((a, b) => a + b), 15680);
    });
  });

  group('percentOfMinor', () {
    test('6% of RM100.00', () {
      expect(percentOfMinor(10000, 600), 600);
    });

    test('rounds half up', () {
      // 6% of RM156.80 = 9.408 -> 9.41
      expect(percentOfMinor(15680, 600), 941);
    });
  });

  group('malaysianCashRoundingAdjustment', () {
    test('rounds to the nearest 5 sen', () {
      expect(malaysianCashRoundingAdjustment(15680), 0);
      expect(malaysianCashRoundingAdjustment(15681), -1);
      expect(malaysianCashRoundingAdjustment(15682), -2);
      expect(malaysianCashRoundingAdjustment(15683), 2);
      expect(malaysianCashRoundingAdjustment(15684), 1);
      expect(malaysianCashRoundingAdjustment(15685), 0);
    });
  });

  group('allocateMinor', () {
    test('parts always sum to the total', () {
      final parts = allocateMinor(100, [1, 1, 1]);
      expect(parts, [34, 33, 33]);
      expect(parts.reduce((a, b) => a + b), 100);
    });

    test('exact split', () {
      expect(allocateMinor(1000, [50, 30, 20]), [500, 300, 200]);
    });

    test('negative totals keep the sign and the sum', () {
      final parts = allocateMinor(-100, [1, 1, 1]);
      expect(parts, [-34, -33, -33]);
    });

    test('rejects bad weights', () {
      expect(() => allocateMinor(100, []), throwsArgumentError);
      expect(() => allocateMinor(100, [0, 0]), throwsArgumentError);
      expect(() => allocateMinor(100, [1, -1]), throwsArgumentError);
    });
  });
}
