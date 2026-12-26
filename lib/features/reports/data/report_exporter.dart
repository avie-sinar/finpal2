import 'dart:convert';
import 'dart:io';

import 'package:finance_planner/core/dates/local_date.dart';
import 'package:finance_planner/features/commitments/domain/commitment_models.dart';
import 'package:finance_planner/features/documents/domain/document_models.dart';
import 'package:finance_planner/features/income/domain/income_models.dart';
import 'package:finance_planner/features/reports/data/pdf_fonts.dart';
import 'package:finance_planner/features/reports/data/report_repository.dart';
import 'package:finance_planner/features/reports/data/summary_pdf.dart';
import 'package:finance_planner/features/reports/domain/csv_export.dart';
import 'package:finance_planner/features/reports/domain/list_csv.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

/// A file made for sharing, and how many transactions it holds.
class ExportedFile {
  const ExportedFile({required this.file, this.rowCount = 0});

  final File file;
  final int rowCount;
}

/// Builds the CSV and PDF files for sharing. Files go in a temporary folder
/// and are handed to the system share sheet by the caller; nothing is
/// uploaded anywhere.
class ReportExporter {
  ReportExporter(
    this._repository,
    this._tempDirectory, {
    Future<PdfFonts?> Function()? loadFonts,
  }) : _loadFonts = loadFonts ?? loadBundledPdfFonts;

  final ReportRepository _repository;
  final Future<Directory> Function() _tempDirectory;
  final Future<PdfFonts?> Function() _loadFonts;

  /// A CSV of every transaction in `[from, toExclusive)`. The file starts
  /// with a UTF-8 byte-order mark, which spreadsheets need to read names
  /// that are not plain English correctly.
  Future<ExportedFile> exportTransactionsCsv({
    required DateTime from,
    required DateTime toExclusive,
  }) async {
    final rows = await _repository.exportRows(
      from: from,
      toExclusive: toExclusive,
    );
    final lastDay = DateTime(
      toExclusive.year,
      toExclusive.month,
      toExclusive.day - 1,
    );
    final name =
        'Transactions ${formatIsoDate(from)} to '
        '${formatIsoDate(lastDay)}.csv';
    final file = await _newFile(name);
    await file.writeAsBytes([
      0xEF,
      0xBB,
      0xBF,
      ...utf8.encode(buildTransactionsCsv(rows)),
    ], flush: true);
    return ExportedFile(file: file, rowCount: rows.length);
  }

  /// A CSV of the transactions with these ids (the ones picked in the list).
  Future<ExportedFile> exportTransactionsCsvFor(List<String> ids) async {
    final rows = await _repository.exportRowsForIds(ids);
    return _writeCsv(
      'Transactions selected.csv',
      buildTransactionsCsv(rows),
      rows.length,
    );
  }

  /// A CSV of the commitments picked in the list.
  Future<ExportedFile> exportCommitmentsCsv(List<LedgerCommitment> items) =>
      _writeCsv('Commitments.csv', buildCommitmentsCsv(items), items.length);

  /// A CSV of the recurring incomes picked in the list.
  Future<ExportedFile> exportIncomesCsv(List<IncomeItem> items) =>
      _writeCsv('Recurring income.csv', buildIncomesCsv(items), items.length);

  /// A CSV of the details of the documents picked in the library.
  Future<ExportedFile> exportDocumentsCsv(List<LedgerDocument> items) =>
      _writeCsv('Documents.csv', buildDocumentsCsv(items), items.length);

  Future<ExportedFile> _writeCsv(String name, String text, int rows) async {
    final file = await _newFile(name);
    await file.writeAsBytes([
      0xEF,
      0xBB,
      0xBF,
      ...utf8.encode(text),
    ], flush: true);
    return ExportedFile(file: file, rowCount: rows);
  }

  /// The PDF summary of [month].
  Future<ExportedFile> exportSummaryPdf(DateTime month) async {
    final report = await _repository.summary(month);
    final bytes = await buildSummaryPdf(report, fonts: await _loadFonts());
    final key =
        '${month.year.toString().padLeft(4, '0')}-'
        '${month.month.toString().padLeft(2, '0')}';
    final file = await _newFile('Summary $key.pdf');
    await file.writeAsBytes(bytes, flush: true);
    return ExportedFile(file: file);
  }

  /// Each export goes in its own folder so equal names never collide.
  Future<File> _newFile(String name) async {
    final root = await _tempDirectory();
    final folder = await root.createTemp('report');
    return File('${folder.path}/$name');
  }

  /// Removes the temporary copies (best effort).
  Future<void> cleanUp(List<File> files) async {
    for (final file in files) {
      try {
        final folder = file.parent;
        if (await folder.exists()) await folder.delete(recursive: true);
      } on Object {
        // Temporary files are cleaned by the system eventually.
      }
    }
  }
}

final reportExporterProvider = Provider<ReportExporter>(
  (ref) => ReportExporter(
    ref.watch(reportRepositoryProvider),
    getTemporaryDirectory,
  ),
);
