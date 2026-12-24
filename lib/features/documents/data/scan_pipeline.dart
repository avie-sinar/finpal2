import 'dart:io';

import 'package:finance_planner/features/documents/data/file_store.dart';
import 'package:finance_planner/features/documents/data/pdf_rasterizer.dart';
import 'package:finance_planner/features/documents/data/text_recognizer.dart';
import 'package:finance_planner/features/documents/domain/document_models.dart';
import 'package:finance_planner/features/documents/domain/ocr_models.dart';
import 'package:finance_planner/features/documents/domain/receipt_draft.dart';
import 'package:finance_planner/features/documents/domain/receipt_parser/receipt_parser.dart';

/// The result of reading one or more receipt images.
class ScanResult {
  const ScanResult({
    required this.pages,
    required this.draft,
    required this.check,
    required this.warnings,
    required this.ocrStatus,
    this.originals,
  });

  /// The staged page files, in order. Nothing is permanent until the document
  /// is saved.
  final List<StagedFile> pages;

  /// Same length as [pages] when present: the untouched file a page was made
  /// from (the imported PDF), shared by all of its pages.
  final List<StagedFile?>? originals;
  final ReceiptDraft draft;

  /// Fields the user should look at first.
  final Set<DraftField> check;
  final List<String> warnings;
  final OcrStatus ocrStatus;
}

/// Stage files, read their text, parse it into a draft.
class ScanPipeline {
  ScanPipeline({
    required FileStore store,
    required ReceiptTextRecognizer recognizer,
    PdfRasterizer? rasterizer,
    ReceiptParser parser = const ReceiptParser(),
  }) : _store = store,
       _recognizer = recognizer,
       _rasterizer = rasterizer,
       _parser = parser;

  final FileStore _store;
  final ReceiptTextRecognizer _recognizer;
  final PdfRasterizer? _rasterizer;
  final ReceiptParser _parser;

  /// Imports a PDF: its pages are rendered to images, which are read like
  /// photos. The PDF itself is stored once as the untouched original of every
  /// page. (PDF text layers are not used; rendering and reading the image is
  /// one code path for scanned and digital PDFs alike.)
  ///
  /// Throws [FormatException] if the PDF has too many pages.
  Future<ScanResult> processPdf(
    File pdf, {
    required String currencyCode,
    DateTime? today,
  }) async {
    final rasterizer = _rasterizer;
    if (rasterizer == null) {
      throw StateError('PDF import is not available');
    }
    final work = await Directory.systemTemp.createTemp('receipt_pdf');
    StagedFile? original;
    try {
      final pngs = await rasterizer.rasterize(pdf);
      if (pngs.isEmpty) throw const FormatException('The PDF has no pages');
      final images = <File>[];
      for (var i = 0; i < pngs.length; i++) {
        images.add(
          await File('${work.path}/page-${i + 1}.png').writeAsBytes(pngs[i]),
        );
      }
      original = await _store.stage(
        pdf,
        mimeType: 'application/pdf',
        role: 'original',
      );
      final result = await process(
        images,
        currencyCode: currencyCode,
        today: today,
      );
      return ScanResult(
        pages: result.pages,
        originals: [for (final _ in result.pages) original],
        draft: result.draft,
        check: result.check,
        warnings: result.warnings,
        ocrStatus: result.ocrStatus,
      );
    } on Object {
      if (original != null) await _store.discard(original);
      rethrow;
    } finally {
      await work.delete(recursive: true);
    }
  }

  /// Processes [images] (page order). A page that cannot be read does not stop
  /// the others; if no page can be read the draft is blank and the status is
  /// [OcrStatus.failed], so the user can still file the document by hand.
  ///
  /// Throws [FormatException] for an unsupported file type.
  Future<ScanResult> process(
    List<File> images, {
    required String currencyCode,
    DateTime? today,
  }) async {
    if (images.isEmpty) {
      throw ArgumentError('No images to process');
    }
    final staged = <StagedFile>[];
    try {
      for (final image in images) {
        staged.add(
          await _store.stage(image, mimeType: mimeTypeForPath(image.path)),
        );
      }
    } on Object {
      for (final file in staged) {
        await _store.discard(file);
      }
      rethrow;
    }

    final pageRows = <List<String>>[];
    var readable = 0;
    for (final image in images) {
      try {
        pageRows.add(mergeIntoRows(await _recognizer.recognize(image)));
        readable++;
      } on Object {
        pageRows.add(const []);
      }
    }

    if (readable == 0) {
      return ScanResult(
        pages: staged,
        draft: ReceiptDraft.blank(currencyCode: currencyCode),
        check: DraftField.values.toSet(),
        warnings: const [
          'The text could not be read. Enter the details by hand.',
        ],
        ocrStatus: OcrStatus.failed,
      );
    }

    final parsed = _parser.parse(pageRows, today: today);
    final seeded = ReceiptDraft.fromParsed(parsed, currencyCode: currencyCode);
    return ScanResult(
      pages: staged,
      draft: seeded.draft,
      check: seeded.check,
      warnings: [
        ...parsed.warnings,
        if (readable < images.length)
          'Some pages could not be read; check the totals carefully.',
      ],
      ocrStatus: OcrStatus.done,
    );
  }
}

/// MIME type for an image path. Throws [FormatException] for anything the
/// store does not handle.
String mimeTypeForPath(String path) {
  final dot = path.lastIndexOf('.');
  final ext = dot < 0 ? '' : path.substring(dot + 1).toLowerCase();
  return switch (ext) {
    'jpg' || 'jpeg' => 'image/jpeg',
    'png' => 'image/png',
    'webp' => 'image/webp',
    'heic' || 'heif' => 'image/heic',
    _ => throw const FormatException('Unsupported file type'),
  };
}
