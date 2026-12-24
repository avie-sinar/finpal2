import 'dart:typed_data';

import 'package:finance_planner/core/dates/local_date.dart';
import 'package:finance_planner/features/reports/data/pdf_fonts.dart';
import 'package:finance_planner/features/reports/domain/report_calculator.dart';
import 'package:finance_planner/features/reports/domain/report_format.dart';
import 'package:finance_planner/features/reports/domain/report_models.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

/// The one-month PDF summary: totals, spending by category, the last months'
/// trend and what changed since the month before. Amounts are in the default
/// currency. With [fonts] the PDF draws names in Greek, Cyrillic, Vietnamese
/// and (when present) Chinese too; without them it uses the PDF's standard
/// fonts, which only draw Latin letters.
Future<Uint8List> buildSummaryPdf(
  SummaryReport report, {
  PdfFonts? fonts,
}) async {
  final currency = report.currencyCode;
  String money(int minor) => formatReportAmount(minor, currency);

  String sliceName(SpendSlice slice) => switch (slice.kind) {
    SliceKind.other => 'Other',
    SliceKind.uncategorised => 'Uncategorised',
    SliceKind.category =>
      report.spending.labels[slice.categoryId]?.name ?? 'Unknown',
  };

  String changeName(CategoryChange change) => change.categoryId == null
      ? 'Uncategorised'
      : report.comparison.labels[change.categoryId]?.name ?? 'Unknown';

  final month = formatMonthYear(report.month);
  final previous = formatMonthYear(report.comparison.previousMonth);
  final totals = report.totals;

  // The large Chinese font is read only if a name needs it.
  pw.Font? cjk;
  if (fonts?.loadCjk case final load?) {
    final names = [
      for (final slice in report.spending.slices) sliceName(slice),
      for (final change in report.comparison.changes) changeName(change),
    ];
    if (needsCjkFont(names)) cjk = await load();
  }
  final document = pw.Document(
    title: 'Summary $month',
    theme: fonts == null
        ? null
        : pw.ThemeData.withFont(
            base: fonts.regular,
            bold: fonts.bold,
            fontFallback: [?cjk],
          ),
  );
  document.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(36),
      build: (_) => [
        pw.Text(
          'Financial summary',
          style: pw.TextStyle(fontSize: 22, fontWeight: pw.FontWeight.bold),
        ),
        pw.Text(month, style: const pw.TextStyle(fontSize: 14)),
        pw.SizedBox(height: 4),
        pw.Text(
          'All amounts in $currency. Transfers between accounts are not '
          'counted.',
          style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700),
        ),
        _heading('This month'),
        _table(
          ['', 'Amount'],
          [
            ['Income', money(totals.incomeMinor)],
            ['Spending', money(totals.expenseMinor)],
            ['Net', money(totals.netMinor)],
          ],
        ),
        _heading('Spending by category'),
        if (report.spending.slices.isEmpty)
          _note('No spending recorded this month.')
        else
          _table(
            ['Category', 'Amount', 'Share'],
            [
              for (final slice in report.spending.slices)
                [
                  sliceName(slice),
                  money(slice.totalMinor),
                  formatShare(slice.shareBasisPoints),
                ],
            ],
          ),
        _heading('Last ${report.trend.points.length} months'),
        _table(
          ['Month', 'Income', 'Spending', 'Net'],
          [
            for (final point in report.trend.points)
              [
                formatMonthYear(point.month),
                money(point.incomeMinor),
                money(point.expenseMinor),
                money(point.netMinor),
              ],
          ],
        ),
        _heading('Spending compared with $previous'),
        if (report.comparison.changes.isEmpty)
          _note('No spending in either month.')
        else
          _table(
            ['Category', month, previous, 'Change'],
            [
              for (final change in report.comparison.changes)
                [
                  changeName(change),
                  money(change.currentMinor),
                  money(change.previousMinor),
                  '${money(change.changeMinor)} '
                      '(${formatChange(change.changeBasisPoints)})',
                ],
            ],
          ),
      ],
    ),
  );
  return document.save();
}

pw.Widget _heading(String text) => pw.Padding(
  padding: const pw.EdgeInsets.only(top: 18, bottom: 6),
  child: pw.Text(
    text,
    style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold),
  ),
);

pw.Widget _note(String text) =>
    pw.Text(text, style: const pw.TextStyle(color: PdfColors.grey700));

pw.Widget _table(List<String> headers, List<List<String>> rows) {
  pw.Widget cell(String text, int column, {bool bold = false}) => pw.Padding(
    padding: const pw.EdgeInsets.symmetric(vertical: 3, horizontal: 2),
    child: pw.Text(
      text,
      textAlign: column == 0 ? pw.TextAlign.left : pw.TextAlign.right,
      style: pw.TextStyle(
        fontSize: 10,
        fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
      ),
    ),
  );

  return pw.Table(
    border: const pw.TableBorder(
      horizontalInside: pw.BorderSide(width: 0.3, color: PdfColors.grey400),
      bottom: pw.BorderSide(width: 0.3, color: PdfColors.grey400),
    ),
    defaultColumnWidth: const pw.FlexColumnWidth(),
    columnWidths: const {0: pw.FlexColumnWidth(1.6)},
    children: [
      pw.TableRow(
        children: [
          for (var i = 0; i < headers.length; i++)
            cell(headers[i], i, bold: true),
        ],
      ),
      for (final row in rows)
        pw.TableRow(
          children: [for (var i = 0; i < row.length; i++) cell(row[i], i)],
        ),
    ],
  );
}
