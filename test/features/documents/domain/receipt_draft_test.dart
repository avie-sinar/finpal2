import 'package:finance_planner/features/documents/domain/document_models.dart';
import 'package:finance_planner/features/documents/domain/receipt_draft.dart';
import 'package:finance_planner/features/documents/domain/receipt_parser/parsed_receipt.dart';
import 'package:finance_planner/features/transactions/domain/ledger_transaction.dart';
import 'package:flutter_test/flutter_test.dart';

ParsedReceipt _parsed({
  double merchantConf = 0.8,
  double? taxConf,
  bool withTotal = true,
  List<ParsedItem> items = const [],
  int? rounding,
}) =>
    ParsedReceipt(
      kind: const ParsedField(ParsedDocumentKind.invoice, 0.7),
      merchant: ParsedField('Kedai Ali', merchantConf),
      date: ParsedField(DateTime.utc(2026, 12, 17), 0.85),
      totalMinor: withTotal ? const ParsedField(1250, 0.85) : null,
      taxMinor: taxConf == null ? null : ParsedField(70, taxConf),
      roundingMinor: rounding == null ? null : ParsedField(rounding, 0.7),
      items: items,
    );

const _soap = ParsedItem(
  name: 'SOAP',
  quantityMilli: 2000,
  unitPriceMinor: 500,
  discountMinor: 0,
  totalMinor: 1000,
  confidence: 0.8,
);

void main() {
  group('fromParsed', () {
    test('copies values and flags only the unsure ones', () {
      final seeded = ReceiptDraft.fromParsed(
        _parsed(merchantConf: 0.6, taxConf: 0.6),
        currencyCode: 'MYR',
      );
      final d = seeded.draft;
      expect(d.kind, DocumentKind.invoice);
      expect(d.merchant, 'Kedai Ali');
      expect(d.date, DateTime(2026, 12, 17));
      expect(d.totalMinor, 1250);
      expect(d.taxMinor, 70);
      expect(seeded.check, {DraftField.merchant, DraftField.tax});
    });

    test('flags a missing total and date but not missing optional fields', () {
      final seeded = ReceiptDraft.fromParsed(
        const ParsedReceipt(
          kind: ParsedField(ParsedDocumentKind.receipt, 0.4),
        ),
        currencyCode: 'MYR',
      );
      expect(
        seeded.check,
        {DraftField.merchant, DraftField.date, DraftField.total},
      );
    });

    test('always flags items as suggestions', () {
      final seeded = ReceiptDraft.fromParsed(
        _parsed(items: [_soap]),
        currencyCode: 'MYR',
      );
      expect(seeded.check, contains(DraftField.items));
      expect(seeded.draft.items.single.totalMinor, 1000);
    });

    test('overall confidence averages total, date and merchant', () {
      final seeded = ReceiptDraft.fromParsed(_parsed(), currencyCode: 'MYR');
      // (0.85 + 0.85 + 0.8) / 3 = 0.8333...
      expect(seeded.draft.ocrConfidence, 83);
      expect(seeded.draft.ocrStatus, OcrStatus.done);
    });
  });

  group('blank', () {
    test('has nothing filled in and failed OCR status', () {
      final d = ReceiptDraft.blank(currencyCode: 'MYR');
      expect(d.merchant, isNull);
      expect(d.totalMinor, isNull);
      expect(d.ocrStatus, OcrStatus.failed);
    });
  });

  group('itemsReconcile', () {
    ReceiptDraft draft(int? total, {int? rounding}) => ReceiptDraft(
          kind: DocumentKind.receipt,
          currencyCode: 'MYR',
          totalMinor: total,
          roundingMinor: rounding,
          items: const [
            DraftItem(name: 'SOAP', quantityMilli: 2000, unitPriceMinor: 500),
          ],
        );

    test('true when items add up to the total', () {
      expect(draft(1000).itemsReconcile, isTrue);
    });

    test('counts the rounding line', () {
      expect(draft(998, rounding: -2).itemsReconcile, isTrue);
      expect(draft(1000, rounding: -2).itemsReconcile, isFalse);
    });

    test('false without items or total', () {
      expect(draft(null).itemsReconcile, isFalse);
      expect(
        const ReceiptDraft(
          kind: DocumentKind.receipt,
          currencyCode: 'MYR',
          totalMinor: 100,
        ).itemsReconcile,
        isFalse,
      );
    });
  });

  group('toTransactionInput', () {
    final fallback = DateTime(2026, 12, 19);

    test('uses items for the total only when they reconcile', () {
      const reconciled = ReceiptDraft(
        kind: DocumentKind.receipt,
        currencyCode: 'MYR',
        merchant: ' Kedai Ali ',
        totalMinor: 998,
        roundingMinor: -2,
        items: [
          DraftItem(name: 'SOAP', quantityMilli: 2000, unitPriceMinor: 500),
        ],
      );
      final t = reconciled.toTransactionInput(
        accountId: 'a1',
        fallbackDate: fallback,
        categoryId: 'c1',
      );
      expect(t.title, 'Kedai Ali');
      expect(t.type, TxType.expense);
      expect(t.totalMode, TotalMode.fromItems);
      expect(t.roundingAdjustmentMinor, -2);
      expect(t.items.single.name, 'SOAP');
      expect(t.categoryId, 'c1');
    });

    test('otherwise uses the printed total and keeps the items', () {
      const mismatch = ReceiptDraft(
        kind: DocumentKind.receipt,
        currencyCode: 'MYR',
        merchant: 'Kedai Ali',
        totalMinor: 1250,
        roundingMinor: -2,
        items: [
          DraftItem(name: 'SOAP', quantityMilli: 2000, unitPriceMinor: 500),
        ],
      );
      final t = mismatch.toTransactionInput(
        accountId: 'a1',
        fallbackDate: fallback,
      );
      expect(t.totalMode, TotalMode.manual);
      expect(t.manualAmountMinor, 1250);
      expect(t.roundingAdjustmentMinor, 0);
      expect(t.items, hasLength(1));
    });

    test('falls back to the kind for the title and to the given date', () {
      const blank = ReceiptDraft(
        kind: DocumentKind.bill,
        currencyCode: 'MYR',
        merchant: '  ',
        totalMinor: 100,
        notes: '  ',
      );
      final t = blank.toTransactionInput(
        accountId: 'a1',
        fallbackDate: fallback,
      );
      expect(t.title, 'Bill');
      expect(t.occurredOn, fallback);
      expect(t.notes, isNull);
    });

    test('passes the exchange rate and payment method through', () {
      final d = ReceiptDraft(
        kind: DocumentKind.receipt,
        currencyCode: 'SGD',
        merchant: 'Shop',
        date: DateTime(2026, 12, 1),
        totalMinor: 100,
        paymentMethod: 'Cash',
      );
      final t = d.toTransactionInput(
        accountId: 'a1',
        fallbackDate: fallback,
        exchangeRateMicro: 3300000,
      );
      expect(t.exchangeRateMicro, 3300000);
      expect(t.paymentMethod, 'Cash');
      expect(t.occurredOn, DateTime(2026, 12, 1));
    });
  });

  test('toDocumentInput and toDuplicateQuery carry the same facts', () {
    final d = ReceiptDraft(
      kind: DocumentKind.receipt,
      currencyCode: 'MYR',
      merchant: 'Kedai Ali',
      date: DateTime(2026, 12, 17),
      documentNumber: 'R-1',
      totalMinor: 1250,
      ocrConfidence: 80,
    );
    final doc = d.toDocumentInput();
    expect(doc.merchant, 'Kedai Ali');
    expect(doc.totalMinor, 1250);
    expect(doc.ocrConfidence, 80);
    final q = d.toDuplicateQuery('hash');
    expect(q.contentHash, 'hash');
    expect(q.merchant, 'Kedai Ali');
    expect(q.documentNumber, 'R-1');
    expect(q.totalMinor, 1250);
  });
}
