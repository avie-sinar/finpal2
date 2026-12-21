import 'package:finance_planner/features/reports/domain/csv_export.dart';
import 'package:flutter_test/flutter_test.dart';

CsvTransactionRow _row({
  String title = 'Lunch',
  String? notes,
  String? category = 'Groceries',
  int amount = 1250,
  String currency = 'MYR',
  int base = 1250,
}) =>
    CsvTransactionRow(
      date: '2026-12-10',
      title: title,
      type: 'expense',
      category: category,
      account: 'Cash',
      amountMinor: amount,
      currencyCode: currency,
      baseAmountMinor: base,
      baseCurrencyCode: 'MYR',
      notes: notes,
    );

void main() {
  group('csvText', () {
    test('plain text is left alone', () {
      expect(csvText('Lunch'), 'Lunch');
      expect(csvText(null), '');
      expect(csvText(''), '');
    });

    test('commas, quotes and line breaks are quoted', () {
      expect(csvText('a,b'), '"a,b"');
      expect(csvText('say "hi"'), '"say ""hi"""');
      expect(csvText('one\ntwo'), '"one\ntwo"');
      expect(csvText('one\r\ntwo'), '"one\r\ntwo"');
    });

    test('text that a spreadsheet would run as a formula is neutralised', () {
      expect(csvText('=SUM(A1)'), "'=SUM(A1)");
      expect(csvText('+1'), "'+1");
      expect(csvText('-2'), "'-2");
      expect(csvText('@cmd'), "'@cmd");
      expect(csvText('\tx'), "'\tx");
    });

    test('neutralising and quoting combine', () {
      expect(csvText('=HYPERLINK("x","y")'), '"\'=HYPERLINK(""x"",""y"")"');
    });

    test('an equals sign inside the text is harmless', () {
      expect(csvText('a=b'), 'a=b');
    });
  });

  group('csvRaw', () {
    test('numbers and dates are never altered', () {
      expect(csvRaw('-12.50'), '-12.50');
      expect(csvRaw('2026-12-10'), '2026-12-10');
    });
  });

  group('buildTransactionsCsv', () {
    test('has the header then one line per transaction, CRLF ended', () {
      final csv = buildTransactionsCsv([_row(), _row(title: 'Fuel')]);
      final lines = csv.split('\r\n');
      expect(lines.first, csvTransactionHeader.join(','));
      expect(lines, hasLength(4)); // header, 2 rows, trailing empty
      expect(lines.last, isEmpty);
      expect(
        lines[1],
        '2026-12-10,Lunch,expense,Groceries,Cash,,12.50,MYR,12.50,MYR,',
      );
    });

    test('an empty list is just the header', () {
      expect(
        buildTransactionsCsv(const []),
        '${csvTransactionHeader.join(',')}\r\n',
      );
    });

    test('amounts use a dot and no thousands separator', () {
      final csv =
          buildTransactionsCsv([_row(amount: 123456789, base: 123456789)]);
      expect(csv, contains(',1234567.89,MYR,1234567.89,MYR,'));
    });

    test('other currencies show both amounts', () {
      final csv = buildTransactionsCsv(
        [_row(amount: 1000, currency: 'USD', base: 4700)],
      );
      expect(csv, contains(',10.00,USD,47.00,MYR,'));
    });

    test('hostile text in a note cannot become a formula or break a row', () {
      final csv = buildTransactionsCsv(
        [_row(title: '=1+1', notes: 'a,"b"\n=cmd')],
      );
      expect(csv, contains(",'=1+1,"));
      expect(csv, contains('"a,""b""\n=cmd"'));
      // Still one data row: the header, the row, and an empty tail.
      expect(
        csv.split('\r\n').where((l) => l.startsWith('2026-')),
        hasLength(1),
      );
    });

    test('a transfer lists its destination account', () {
      final csv = buildTransactionsCsv([
        const CsvTransactionRow(
          date: '2026-12-11',
          title: 'Top up',
          type: 'transfer',
          account: 'Cash',
          toAccount: 'Bank',
          amountMinor: 5000,
          currencyCode: 'MYR',
          baseAmountMinor: 5000,
          baseCurrencyCode: 'MYR',
        ),
      ]);
      expect(csv, contains('transfer,,Cash,Bank,50.00,'));
    });
  });
}
