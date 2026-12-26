import 'package:finance_planner/features/commitments/domain/commitment_models.dart';
import 'package:finance_planner/features/commitments/domain/recurrence.dart';
import 'package:finance_planner/features/documents/domain/document_models.dart';
import 'package:finance_planner/features/reports/domain/list_csv.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('commitments CSV has a header, one line each and safe cells', () {
    final csv = buildCommitmentsCsv([
      LedgerCommitment(
        id: 'c1',
        name: '=Rent, flat',
        expectedAmountMinor: 120050,
        currencyCode: 'MYR',
        frequency: CommitmentFrequency.monthly,
        rule: const RecurrenceRule(unit: RecurrenceUnit.monthly),
        startDate: DateTime(2026, 1, 5),
        isActive: false,
        nextDueDate: DateTime(2027, 1, 5),
      ),
    ]);
    final lines = csv.trimRight().split('\r\n');
    expect(lines, hasLength(2));
    expect(lines.first, startsWith('Name,Provider,Amount'));
    // The name starts with "=" so it is neutralised, and the comma quoted.
    expect(lines[1], startsWith('"\'=Rent, flat",'));
    expect(lines[1], contains(',1200.50,MYR,Monthly,2026-01-05,,2027-01-05,'));
    expect(lines[1], contains(',Paused,'));
  });

  test('documents CSV has a header and one line each', () {
    final csv = buildDocumentsCsv([
      const LedgerDocument(
        id: 'd1',
        kind: DocumentKind.receipt,
        currencyCode: 'MYR',
        ocrStatus: OcrStatus.none,
        pageCount: 2,
        linkedTransactionCount: 1,
        createdAt: 0,
        merchant: 'Shop',
        documentDate: '2026-03-04',
        totalMinor: 1999,
      ),
    ]);
    final lines = csv.trimRight().split('\r\n');
    expect(lines, hasLength(2));
    expect(lines.first, startsWith('Merchant,Type,Document number'));
    expect(lines[1], 'Shop,Receipt,,2026-03-04,,,19.99,MYR,2,1,');
  });
}
