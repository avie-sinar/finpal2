import 'package:finance_planner/core/money/money.dart';

/// One transaction as exported. Amounts are minor units.
class CsvTransactionRow {
  const CsvTransactionRow({
    required this.date,
    required this.title,
    required this.type,
    required this.amountMinor,
    required this.currencyCode,
    required this.baseAmountMinor,
    required this.baseCurrencyCode,
    this.category,
    this.account,
    this.toAccount,
    this.notes,
  });

  /// Local calendar day, `YYYY-MM-DD`.
  final String date;
  final String title;

  /// income, expense or transfer.
  final String type;
  final String? category;
  final String? account;
  final String? toAccount;
  final int amountMinor;
  final String currencyCode;
  final int baseAmountMinor;
  final String baseCurrencyCode;
  final String? notes;
}

const List<String> csvTransactionHeader = [
  'Date',
  'Title',
  'Type',
  'Category',
  'Account',
  'To account',
  'Amount',
  'Currency',
  'Amount in default currency',
  'Default currency',
  'Notes',
];

/// A text cell. Quoted when it holds a comma, quote or line break, and
/// neutralised when it starts with a character a spreadsheet would read as a
/// formula (`=`, `+`, `-`, `@`, tab, carriage return): a leading apostrophe
/// is added, so opening the file can never run something typed into a note.
String csvText(String? value) {
  var text = value ?? '';
  if (text.isNotEmpty && '=+-@\t\r'.contains(text[0])) text = "'$text";
  return _quoteIfNeeded(text);
}

/// A cell the app produced itself (a number or a date): never altered.
String csvRaw(String value) => _quoteIfNeeded(value);

String _quoteIfNeeded(String text) {
  if (text.contains(RegExp('[",\r\n]'))) {
    return '"${text.replaceAll('"', '""')}"';
  }
  return text;
}

/// The whole file: a header and one line per transaction, CRLF line ends
/// (what spreadsheets expect), amounts as plain decimals with a dot.
String buildTransactionsCsv(List<CsvTransactionRow> rows) {
  final lines = <String>[csvTransactionHeader.map(csvRaw).join(',')];
  for (final row in rows) {
    lines.add(
      [
        csvRaw(row.date),
        csvText(row.title),
        csvRaw(row.type),
        csvText(row.category),
        csvText(row.account),
        csvText(row.toAccount),
        csvRaw(
          Money(
            row.amountMinor,
            currencyCode: row.currencyCode,
          ).toDecimalString(),
        ),
        csvRaw(row.currencyCode),
        csvRaw(
          Money(
            row.baseAmountMinor,
            currencyCode: row.baseCurrencyCode,
          ).toDecimalString(),
        ),
        csvRaw(row.baseCurrencyCode),
        csvText(row.notes),
      ].join(','),
    );
  }
  return '${lines.join('\r\n')}\r\n';
}
