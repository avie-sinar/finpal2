import 'dart:convert';
import 'dart:io';

import 'package:finance_planner/features/documents/data/document_exporter.dart';
import 'package:finance_planner/features/documents/data/file_store.dart';
import 'package:finance_planner/features/documents/domain/document_models.dart';
import 'package:flutter_test/flutter_test.dart';

const _png =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==';

LedgerDocument _doc({String? merchant, String? date}) => LedgerDocument(
      id: 'd1',
      kind: DocumentKind.receipt,
      merchant: merchant,
      documentDate: date,
      currencyCode: 'MYR',
      ocrStatus: OcrStatus.done,
      pageCount: 1,
      linkedTransactionCount: 0,
      createdAt: 0,
    );

void main() {
  group('exportFileName', () {
    test('uses merchant and date', () {
      expect(
        exportFileName(_doc(merchant: 'Kedai Ali', date: '2026-12-17'), 'pdf'),
        'Kedai Ali 2026-12-17.pdf',
      );
    });

    test('drops characters that are not safe in file names', () {
      expect(
        exportFileName(_doc(merchant: r'A&B/C: "Shop"?'), 'pdf'),
        'ABC Shop.pdf',
      );
    });

    test('falls back to the kind when there is nothing usable', () {
      expect(exportFileName(_doc(merchant: '***'), 'jpg'), 'Document.jpg');
      expect(exportFileName(_doc(), 'jpg'), 'Receipt.jpg');
    });

    test('adds a page number', () {
      expect(
        exportFileName(_doc(merchant: 'Shop'), 'png', page: 2),
        'Shop page 2.png',
      );
    });
  });

  group('DocumentExporter', () {
    late Directory dir;
    late FileStore store;
    late DocumentExporter exporter;

    setUp(() {
      dir = Directory.systemTemp.createTempSync('exporter_test');
      store = FileStore(Directory('${dir.path}/store'));
      exporter = DocumentExporter(store, () async {
        return Directory('${dir.path}/tmp')..createSync(recursive: true);
      });
    });

    tearDown(() => dir.deleteSync(recursive: true));

    Future<DocumentDetail> detail(List<String> mimes) async {
      final pages = <DocumentPageInfo>[];
      for (var i = 0; i < mimes.length; i++) {
        final staged = await store.stageBytes(
          base64Decode(_png),
          mimeType: mimes[i],
        );
        await store.commit(staged);
        pages.add(
          DocumentPageInfo(
            id: 'p$i',
            pageNo: i + 1,
            fileId: staged.id,
            relativePath: staged.relativePath,
            mimeType: mimes[i],
          ),
        );
      }
      return DocumentDetail(
        document: _doc(merchant: 'Kedai Ali', date: '2026-12-17'),
        pages: pages,
        linkedTransactions: const [],
      );
    }

    test('builds a PDF with every page', () async {
      final file = await exporter.exportPdf(
        await detail(['image/png', 'image/jpeg']),
      );
      final bytes = await file.readAsBytes();
      expect(utf8.decode(bytes.sublist(0, 4)), '%PDF');
      expect(file.path, endsWith('Kedai Ali 2026-12-17.pdf'));
      expect(file.path, isNot(contains('/store/')));
    });

    test('refuses page types that cannot go in a PDF', () async {
      final data = await detail(['image/webp']);
      expect(() => exporter.exportPdf(data), throwsFormatException);
    });

    test('copies images under readable names', () async {
      final files = await exporter.exportImages(
        await detail(['image/png', 'image/png']),
      );
      expect(files, hasLength(2));
      expect(files[0].path, endsWith('Kedai Ali 2026-12-17 page 1.png'));
      expect(files[1].path, endsWith('Kedai Ali 2026-12-17 page 2.png'));
      expect(files[0].readAsBytesSync(), base64Decode(_png));
    });

    test('a single image keeps the plain name', () async {
      final files = await exporter.exportImages(await detail(['image/png']));
      expect(files.single.path, endsWith('Kedai Ali 2026-12-17.png'));
    });

    test('cleanUp removes the temporary copies', () async {
      final files = await exporter.exportImages(await detail(['image/png']));
      await exporter.cleanUp(files);
      expect(files.single.existsSync(), isFalse);
      expect(files.single.parent.existsSync(), isFalse);
    });
  });
}
