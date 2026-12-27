import 'package:finance_planner/core/dates/local_date.dart';
import 'package:finance_planner/core/money/money.dart';
import 'package:finance_planner/features/commitments/domain/commitment_models.dart';
import 'package:finance_planner/features/documents/domain/document_models.dart';
import 'package:finance_planner/features/income/domain/income_models.dart';
import 'package:finance_planner/features/reports/domain/csv_export.dart';

String _amount(int? minor, String currencyCode) => minor == null
    ? ''
    : Money(minor, currencyCode: currencyCode).toDecimalString();

String _date(DateTime? date) => date == null ? '' : formatIsoDate(date);

String _line(List<String> cells) => cells.join(',');

/// A CSV of the given commitments (what is stored, not their payments), with
/// the same cell rules as the transactions file.
String buildCommitmentsCsv(List<LedgerCommitment> items) {
  final lines = <String>[
    _line(
      [
        'Name',
        'Provider',
        'Amount',
        'Currency',
        'Repeats',
        'Starts',
        'Ends',
        'Next due',
        'Status',
        'Category',
        'Account',
        'Payment method',
        'Notes',
      ].map(csvRaw).toList(),
    ),
  ];
  for (final c in items) {
    lines.add(
      _line([
        csvText(c.name),
        csvText(c.provider),
        csvRaw(_amount(c.expectedAmountMinor, c.currencyCode)),
        csvRaw(c.currencyCode),
        csvText(c.frequency.label),
        csvRaw(_date(c.startDate)),
        csvRaw(_date(c.endDate)),
        csvRaw(_date(c.nextDueDate)),
        csvRaw(c.isActive ? 'Active' : 'Paused'),
        csvText(c.categoryName),
        csvText(c.accountName),
        csvText(c.paymentMethod),
        csvText(c.description),
      ]),
    );
  }
  return '${lines.join('\r\n')}\r\n';
}

/// A CSV of the given documents' details (not the files themselves).
String buildDocumentsCsv(List<LedgerDocument> items) {
  final lines = <String>[
    _line(
      [
        'Merchant',
        'Type',
        'Document number',
        'Date',
        'Subtotal',
        'Tax',
        'Total',
        'Currency',
        'Pages',
        'Linked transactions',
        'Flags',
        'Notes',
      ].map(csvRaw).toList(),
    ),
  ];
  for (final d in items) {
    lines.add(
      _line([
        csvText(d.merchant),
        csvRaw(d.kind.label),
        csvText(d.documentNumber),
        csvRaw(d.documentDate ?? ''),
        csvRaw(_amount(d.subtotalMinor, d.currencyCode)),
        csvRaw(_amount(d.taxMinor, d.currencyCode)),
        csvRaw(_amount(d.totalMinor, d.currencyCode)),
        csvRaw(d.currencyCode),
        csvRaw('${d.pageCount}'),
        csvRaw('${d.linkedTransactionCount}'),
        csvText(
          [
            for (final flag in DocumentFlag.values)
              if (d.flags.contains(flag)) flag.label,
            for (final label in d.labels) label.name,
          ].join('; '),
        ),
        csvText(d.notes),
      ]),
    );
  }
  return '${lines.join('\r\n')}\r\n';
}

/// A CSV of the given recurring incomes (what is set up, not what was
/// received).
String buildIncomesCsv(List<IncomeItem> items) {
  final lines = <String>[
    _line(
      [
        'Name',
        'Type',
        'Amount',
        'Currency',
        'Repeats',
        'Starts',
        'Ends',
        'Next due',
        'Status',
        'Account',
        'Notes',
      ].map(csvRaw).toList(),
    ),
  ];
  for (final i in items) {
    lines.add(
      _line([
        csvText(i.name),
        csvRaw(i.isSalary ? 'Salary' : 'Income'),
        csvRaw(_amount(i.expectedAmountMinor, i.currencyCode)),
        csvRaw(i.currencyCode),
        csvText(i.frequency.label),
        csvRaw(_date(i.startDate)),
        csvRaw(_date(i.endDate)),
        csvRaw(_date(i.nextDue)),
        csvRaw(i.isActive ? 'Active' : 'Paused'),
        csvText(i.accountName),
        csvText(i.note),
      ]),
    );
  }
  return '${lines.join('\r\n')}\r\n';
}
