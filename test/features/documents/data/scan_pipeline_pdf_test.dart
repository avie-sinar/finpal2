import 'dart:io';
import 'dart:typed_data';

import 'package:finance_planner/features/documents/data/file_store.dart';
import 'package:finance_planner/features/documents/data/pdf_rasterizer.dart';
import 'package:finance_planner/features/documents/data/scan_pipeline.dart';
import 'package:finance_planner/features/documents/data/text_recognizer.dart';
import 'package:finance_planner/features/documents/domain/document_models.dart';
import 'package:finance_planner/features/documents/domain/ocr_models.dart';
import 'package:flutter_test/flutter_test.dart';

class _Recognizer implements ReceiptTextRecognizer {
  @override
  Future<List<OcrLine>> recognize(File image) async => const [
    OcrLine('KEDAI ALI'),
    OcrLine('Date: 17/12/2026'),
    OcrLine('TOTAL 12.50'),
  ];

  @override
  Future<void> dispose() async {}
}

class _Rasterizer implements PdfRasterizer {
  _Rasterizer(this.pages, {this.fail = false});

  final int pages;
  final bool fail;

  @override
  Future<List<Uint8List>> rasterize(File pdf, {int maxPages = 10}) async {
    if (fail || pages > maxPages) {
      throw FormatException('More than $maxPages pages');
    }
    return [
      for (var i = 0; i < pages; i++) Uint8List.fromList([i, 1, 2, 3]),
    ];
  }
}

void main() {
  late Directory dir;
  late FileStore store;
  late File pdf;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('scan_pdf_test');
    store = FileStore(Directory('${dir.path}/store'));
    pdf = File('${dir.path}/in.pdf')..writeAsBytesSync([37, 80, 68, 70, 1]);
  });

  tearDown(() => dir.deleteSync(recursive: true));

  ScanPipeline pipeline(PdfRasterizer r) =>
      ScanPipeline(store: store, recognizer: _Recognizer(), rasterizer: r);

  test('stages PNG pages and keeps the PDF as their shared original', () async {
    final result = await pipeline(
      _Rasterizer(2),
    ).processPdf(pdf, currencyCode: 'MYR', today: DateTime.utc(2026, 12, 19));
    expect(result.pages, hasLength(2));
    expect(result.pages.every((p) => p.mimeType == 'image/png'), isTrue);
    final originals = result.originals!;
    expect(originals, hasLength(2));
    expect(identical(originals[0], originals[1]), isTrue);
    expect(originals.first!.mimeType, 'application/pdf');
    expect(originals.first!.role, 'original');
    expect(result.draft.totalMinor, 1250);
    expect(result.ocrStatus, OcrStatus.done);
  });

  test('too many pages is an error and leaves nothing staged', () async {
    await expectLater(
      pipeline(_Rasterizer(11)).processPdf(pdf, currencyCode: 'MYR'),
      throwsA(
        isA<FormatException>().having(
          (e) => e.message,
          'message',
          contains('More than'),
        ),
      ),
    );
    expect(_stagedFiles(dir), isEmpty);
  });

  test('a failure discards the staged PDF', () async {
    await expectLater(
      pipeline(_Rasterizer(1, fail: true)).processPdf(pdf, currencyCode: 'MYR'),
      throwsFormatException,
    );
    expect(_stagedFiles(dir), isEmpty);
  });

  test('works folders are removed afterwards', () async {
    final before = _tempFolders();
    await pipeline(_Rasterizer(1)).processPdf(pdf, currencyCode: 'MYR');
    expect(_tempFolders().difference(before), isEmpty);
  });
}

List<File> _stagedFiles(Directory dir) {
  final tmp = Directory('${dir.path}/store/tmp');
  if (!tmp.existsSync()) return [];
  return tmp.listSync().whereType<File>().toList();
}

Set<String> _tempFolders() => Directory.systemTemp
    .listSync()
    .whereType<Directory>()
    .map((d) => d.path)
    .where((p) => p.contains('receipt_pdf'))
    .toSet();
