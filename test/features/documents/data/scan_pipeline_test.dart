import 'dart:io';

import 'package:finance_planner/features/documents/data/file_store.dart';
import 'package:finance_planner/features/documents/data/scan_pipeline.dart';
import 'package:finance_planner/features/documents/data/text_recognizer.dart';
import 'package:finance_planner/features/documents/domain/document_models.dart';
import 'package:finance_planner/features/documents/domain/ocr_models.dart';
import 'package:finance_planner/features/documents/domain/receipt_draft.dart';
import 'package:flutter_test/flutter_test.dart';

/// Returns scripted lines per call; a null entry makes that call throw.
class _FakeRecognizer implements ReceiptTextRecognizer {
  _FakeRecognizer(this._pages);

  final List<List<OcrLine>?> _pages;
  int calls = 0;

  @override
  Future<List<OcrLine>> recognize(File image) async {
    final page = _pages[calls++];
    if (page == null) throw StateError('unreadable');
    return page;
  }

  @override
  Future<void> dispose() async {}
}

void main() {
  late Directory dir;
  late FileStore store;
  final today = DateTime.utc(2026, 12, 19);

  setUp(() {
    dir = Directory.systemTemp.createTempSync('scan_pipeline_test');
    store = FileStore(Directory('${dir.path}/store'));
  });

  tearDown(() => dir.deleteSync(recursive: true));

  File image(String name) =>
      File('${dir.path}/$name')..writeAsBytesSync(name.codeUnits);

  ScanPipeline pipeline(List<List<OcrLine>?> pages) =>
      ScanPipeline(store: store, recognizer: _FakeRecognizer(pages));

  List<OcrLine> receiptLines() => const [
        OcrLine('KEDAI ALI'),
        OcrLine('Date: 17/12/2026'),
        OcrLine('TOTAL 12.50'),
      ];

  test('reads one image into a staged page and a draft', () async {
    final result = await pipeline([receiptLines()]).process(
      [image('a.jpg')],
      currencyCode: 'MYR',
      today: today,
    );

    expect(result.pages, hasLength(1));
    expect(File(result.pages.single.tempPath).existsSync(), isTrue);
    expect(result.ocrStatus, OcrStatus.done);
    expect(result.draft.merchant, 'KEDAI ALI');
    expect(result.draft.date, DateTime(2026, 12, 17));
    expect(result.draft.totalMinor, 1250);
    expect(result.draft.currencyCode, 'MYR');
    expect(result.check, isNot(contains(DraftField.total)));
  });

  test('a page that cannot be read does not stop the others', () async {
    final result = await pipeline([null, receiptLines()]).process(
      [image('a.jpg'), image('b.png')],
      currencyCode: 'MYR',
      today: today,
    );
    expect(result.pages, hasLength(2));
    expect(result.ocrStatus, OcrStatus.done);
    expect(result.draft.totalMinor, 1250);
    expect(
      result.warnings.any((w) => w.contains('Some pages could not be read')),
      isTrue,
    );
  });

  test('when nothing can be read the draft is blank but the pages are kept',
      () async {
    final result = await pipeline([null]).process(
      [image('a.jpg')],
      currencyCode: 'MYR',
      today: today,
    );
    expect(result.ocrStatus, OcrStatus.failed);
    expect(result.draft.totalMinor, isNull);
    expect(result.check, DraftField.values.toSet());
    expect(result.pages, hasLength(1));
    expect(File(result.pages.single.tempPath).existsSync(), isTrue);
  });

  test('an unsupported file leaves nothing staged', () async {
    await expectLater(
      pipeline([receiptLines()]).process(
        [image('a.jpg'), image('notes.txt')],
        currencyCode: 'MYR',
      ),
      throwsFormatException,
    );
    final tmp = Directory('${dir.path}/store/tmp');
    expect(tmp.listSync(), isEmpty);
  });

  test('rejects an empty list', () async {
    await expectLater(
      pipeline(const []).process(const [], currencyCode: 'MYR'),
      throwsArgumentError,
    );
  });

  test('mimeTypeForPath', () {
    expect(mimeTypeForPath('/x/a.JPG'), 'image/jpeg');
    expect(mimeTypeForPath('a.jpeg'), 'image/jpeg');
    expect(mimeTypeForPath('a.png'), 'image/png');
    expect(mimeTypeForPath('a.webp'), 'image/webp');
    expect(mimeTypeForPath('a.heic'), 'image/heic');
    expect(() => mimeTypeForPath('a.pdf'), throwsFormatException);
    expect(() => mimeTypeForPath('noextension'), throwsFormatException);
  });
}
