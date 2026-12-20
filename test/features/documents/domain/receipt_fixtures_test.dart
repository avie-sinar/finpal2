import 'package:finance_planner/features/documents/domain/receipt_parser/receipt_accuracy.dart';
import 'package:finance_planner/features/documents/domain/receipt_parser/receipt_parser.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/receipt_fixtures.dart';

/// Regression suite over `test/fixtures/receipts`.
///
/// The fixtures are SYNTHETIC: invented merchants, typical Malaysian layouts.
/// They guard against regressions; they are not a measure of accuracy on real
/// photos. Run `dart run tool/receipt_accuracy.dart <folder>` on real OCR text
/// for that.
void main() {
  final cases = loadReceiptCases('test/fixtures/receipts');
  final today = DateTime.utc(2026, 12, 18);

  test('fixture corpus is present', () {
    expect(cases.length, greaterThanOrEqualTo(12));
    expect(cases.every((c) => c.expected.isNotEmpty), isTrue);
  });

  for (final c in cases) {
    test('parses ${c.name}', () {
      final report = ReceiptAccuracy.evaluate(
        const ReceiptParser(),
        [c],
        today: today,
      );
      expect(report.mismatches, isEmpty, reason: report.format());
    });
  }

  test('accuracy report covers every fixture field', () {
    final report = ReceiptAccuracy.evaluate(
      const ReceiptParser(),
      cases,
      today: today,
    );
    expect(report.totalWrong, 0, reason: report.format());
    expect(report.totalCorrect, report.totalScored);
    expect(report.format(), contains('overall:'));
  });

  test('report flags wrong and missing values separately', () {
    final report = ReceiptAccuracy.evaluate(
      const ReceiptParser(),
      [
        const ReceiptCase(
          name: 'synthetic',
          pages: [
            ['SHOP ONE', 'TOTAL 5.00'],
          ],
          expected: {'total': 999, 'date': '2026-01-01'},
        ),
      ],
      today: today,
    );
    expect(report.fields['total']!.wrong, 1);
    expect(report.fields['date']!.missing, 1);
    expect(report.mismatches, hasLength(2));
  });
}
