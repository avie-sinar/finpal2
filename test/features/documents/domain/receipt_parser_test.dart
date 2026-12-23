import 'package:finance_planner/features/documents/domain/receipt_parser/parsed_receipt.dart';
import 'package:finance_planner/features/documents/domain/receipt_parser/receipt_parser.dart';
import 'package:flutter_test/flutter_test.dart';

final DateTime _today = DateTime.utc(2026, 12, 18);

ParsedReceipt _parse(List<String> lines) =>
    const ReceiptParser().parse([lines], today: _today);

DateTime _d(int y, int m, int d) => DateTime.utc(y, m, d);

void main() {
  group('amounts', () {
    test('reads thousands separators', () {
      expect(_parse(['SHOP ONE', 'TOTAL 1,234.50']).totalMinor?.value, 123450);
    });

    test('ignores percentages when reading tax', () {
      final r = _parse([
        'SHOP ONE',
        'SUBTOTAL 100.00',
        'SST 6.00% 6.00',
        'TOTAL 106.00',
      ]);
      expect(r.taxMinor?.value, 600);
      expect(r.subtotalMinor?.value, 10000);
      expect(r.totalMinor?.value, 10600);
    });

    test('reads a label whose amount is on the next line', () {
      expect(
        _parse(['SHOP ONE', 'GRAND TOTAL', 'RM 12.30']).totalMinor?.value,
        1230,
      );
    });
  });

  group('total', () {
    test('does not mistake "TOTAL QTY" for the total', () {
      expect(
        _parse(['SHOP ONE', 'TOTAL QTY 3', 'TOTAL 8.00']).totalMinor?.value,
        800,
      );
    });

    test('falls back to cash minus change with low confidence', () {
      final r = _parse([
        'SHOP ONE',
        'ITEM A 5.00',
        'CASH 10.00',
        'CHANGE 4.50',
      ]);
      expect(r.totalMinor?.value, 550);
      expect(r.totalMinor!.confidence, lessThan(0.7));
    });

    test('is null with a warning when nothing looks like a total', () {
      final r = _parse(['SHOP ONE', 'hello']);
      expect(r.totalMinor, isNull);
      expect(r.warnings, contains('Total amount not found.'));
    });

    test('is high confidence when the parts add up', () {
      final r = _parse([
        'SHOP ONE',
        'SUBTOTAL 100.00',
        'SERVICE CHARGE 10.00',
        'SST 6% 6.60',
        'TOTAL 116.60',
      ]);
      expect(r.totalMinor?.value, 11660);
      expect(r.totalMinor!.confidence, greaterThan(0.9));
      expect(r.warnings, isNot(contains(startsWith('Subtotal'))));
    });

    test('warns when the parts do not add up', () {
      final r = _parse([
        'SHOP ONE',
        'SUBTOTAL 100.00',
        'SST 6% 6.60',
        'TOTAL 120.00',
      ]);
      expect(r.totalMinor?.value, 12000);
      expect(r.warnings, isNotEmpty);
    });
  });

  group('rounding', () {
    test('is negative when the bill was rounded down', () {
      final r = _parse([
        'SHOP ONE',
        'SUBTOTAL 10.07',
        'TOTAL 10.07',
        'ROUNDING -0.02',
        'ROUNDED TOTAL 10.05',
      ]);
      expect(r.roundingMinor?.value, -2);
      expect(r.totalMinor?.value, 1005);
    });

    test('is positive when the bill was rounded up', () {
      final r = _parse([
        'SHOP ONE',
        'TOTAL 10.03',
        'ROUNDING 0.02',
        'ROUNDED TOTAL 10.05',
      ]);
      expect(r.roundingMinor?.value, 2);
      expect(r.totalMinor?.value, 1005);
    });
  });

  group('date', () {
    final cases = <String, DateTime?>{
      'Date: 5/1/26': _d(2026, 1, 5),
      '2026-01-05 10:22': _d(2026, 1, 5),
      '5 Jan 2026': _d(2026, 1, 5),
      'January 5, 2026': _d(2026, 1, 5),
      '03/04/2026': _d(2026, 4, 3), // day first: 3 April
      '01/01/2099': null, // in the future
      '31/02/2026': null, // not a real day
    };
    cases.forEach((text, expected) {
      test('"$text"', () {
        final r = _parse(['SHOP ONE', text, 'TOTAL 1.00']);
        expect(r.date?.value, expected);
      });
    });

    test('prefers the DATE line over a due date', () {
      final r = _parse([
        'SHOP ONE',
        'Due Date: 10/12/2026',
        'Date: 02/12/2026',
        'TOTAL 1.00',
      ]);
      expect(r.date?.value, _d(2026, 12, 2));
    });

    test('is null with a warning when absent', () {
      final r = _parse(['SHOP ONE', 'TOTAL 1.00']);
      expect(r.date, isNull);
      expect(r.warnings, contains('Date not found.'));
    });
  });

  group('payment method', () {
    final cases = <String, String>{
      'TOUCH N GO EWALLET': 'E-wallet',
      'VISA 5.00': 'Credit card',
      'DEBIT CARD 5.00': 'Debit card',
    };
    cases.forEach((text, expected) {
      test(text, () {
        final r = _parse(['SHOP ONE', 'TOTAL 5.00', text]);
        expect(r.paymentMethod?.value, expected);
      });
    });

    test('is null when no tender is named', () {
      expect(_parse(['SHOP ONE', 'TOTAL 5.00']).paymentMethod, isNull);
    });
  });

  group('document number, merchant and kind', () {
    test('reads an invoice number and classifies as invoice', () {
      final r = _parse(['SHOP ONE', 'Invoice No: INV-2026-0042', 'TOTAL 1.00']);
      expect(r.documentNumber?.value, 'INV-2026-0042');
      expect(r.kind.value, ParsedDocumentKind.invoice);
    });

    test('rejects a one- or two-digit "number"', () {
      expect(
        _parse(['SHOP ONE', 'Order no 12', 'TOTAL 1.00']).documentNumber,
        isNull,
      );
    });

    test('prefers the "Paid to" line for the merchant', () {
      final r = _parse([
        'Payment Successful',
        'Paid to: KEDAI RUNCIT ALI',
        'TOTAL 1.00',
      ]);
      expect(r.merchant?.value, 'KEDAI RUNCIT ALI');
    });

    test('classifies a utility bill', () {
      final r = _parse(['TNB BILL', 'Bil No: 123456', 'TOTAL 1.00']);
      expect(r.kind.value, ParsedDocumentKind.bill);
      expect(r.documentNumber?.value, '123456');
    });
  });

  group('items', () {
    test('subtracts a discount line from the previous item', () {
      final r = _parse([
        'SHOP ONE',
        'QTY DESCRIPTION AMOUNT',
        'SOAP 2 x 5.00 10.00',
        'DISC -1.00',
        'TOTAL 9.00',
      ]);
      expect(r.items, hasLength(1));
      final item = r.items.single;
      expect(item.name, 'SOAP');
      expect(item.quantityMilli, 2000);
      expect(item.unitPriceMinor, 500);
      expect(item.discountMinor, 100);
      expect(item.totalMinor, 900);
    });

    test('gives a single-amount item only middling confidence', () {
      final r = _parse([
        'SHOP ONE',
        'ITEM A 5.00',
        'CASH 10.00',
        'CHANGE 4.50',
      ]);
      expect(r.items.single.confidence, lessThan(0.7));
    });
  });

  group('empty input', () {
    test('returns nothing but a warning', () {
      final r = _parse([]);
      expect(r.merchant, isNull);
      expect(r.totalMinor, isNull);
      expect(r.items, isEmpty);
      expect(r.warnings, isNotEmpty);
    });

    test('ignores blank lines and extra whitespace', () {
      final r = _parse(['', '  SHOP ONE  ', '', 'TOTAL   1.00 ']);
      expect(r.merchant?.value, 'SHOP ONE');
      expect(r.totalMinor?.value, 100);
    });
  });
}
