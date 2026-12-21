import 'package:finance_planner/features/reports/domain/report_format.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('formatReportAmount', () {
    test('groups thousands and keeps the sen', () {
      expect(formatReportAmount(123450, 'MYR'), 'MYR 1,234.50');
      expect(formatReportAmount(100000000, 'MYR'), 'MYR 1,000,000.00');
    });

    test('small and zero amounts', () {
      expect(formatReportAmount(5, 'MYR'), 'MYR 0.05');
      expect(formatReportAmount(0, 'MYR'), 'MYR 0.00');
      expect(formatReportAmount(99900, 'MYR'), 'MYR 999.00');
    });

    test('negative amounts have a leading minus', () {
      expect(formatReportAmount(-123450, 'MYR'), '-MYR 1,234.50');
    });

    test('a currency without minor units has no fraction', () {
      expect(formatReportAmount(1234567, 'JPY'), 'JPY 1,234,567');
    });
  });

  group('percentages', () {
    test('a share is rounded down to one decimal', () {
      expect(formatShare(3333), '33.3%');
      expect(formatShare(10000), '100.0%');
      expect(formatShare(5), '0.0%');
      expect(formatShare(99), '0.9%');
    });

    test('a change shows its sign, or a dash with nothing to compare', () {
      expect(formatChange(1250), '+12.5%');
      expect(formatChange(-300), '-3.0%');
      expect(formatChange(0), '+0.0%');
      expect(formatChange(null), '-');
    });
  });
}
