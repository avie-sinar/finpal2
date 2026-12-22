import 'dart:async';
import 'dart:io';

import 'package:finance_planner/core/dates/local_date.dart';
import 'package:finance_planner/core/errors/result.dart';
import 'package:finance_planner/core/theme/app_theme.dart';
import 'package:finance_planner/core/theme/appearance_settings.dart';
import 'package:finance_planner/features/documents/data/document_exporter.dart';
import 'package:finance_planner/features/documents/data/document_providers.dart';
import 'package:finance_planner/features/documents/data/document_repository.dart';
import 'package:finance_planner/features/documents/data/file_store.dart';
import 'package:finance_planner/features/documents/domain/document_models.dart';
import 'package:finance_planner/features/documents/presentation/document_detail_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

final ThemeData _theme =
    AppTheme.build(const AppearanceSettings(), Brightness.light);

LedgerDocument _doc({
  String? merchant = 'Kedai Ali',
  OcrStatus ocr = OcrStatus.done,
  int? confidence = 82,
  bool full = true,
}) =>
    LedgerDocument(
      id: 'd1',
      kind: DocumentKind.receipt,
      currencyCode: 'MYR',
      ocrStatus: ocr,
      ocrConfidence: confidence,
      pageCount: 2,
      linkedTransactionCount: 0,
      createdAt: 0,
      merchant: merchant,
      documentNumber: full ? 'INV-1' : null,
      documentDate: full ? '2026-12-17' : null,
      subtotalMinor: full ? 1000 : null,
      taxMinor: full ? 60 : null,
      totalMinor: full ? 1060 : null,
      notes: full ? 'for lunch' : null,
    );

const _pages = [
  DocumentPageInfo(
    id: 'p1',
    pageNo: 1,
    fileId: 'f1',
    relativePath: 'documents/a.jpg',
    mimeType: 'image/jpeg',
  ),
  DocumentPageInfo(
    id: 'p2',
    pageNo: 2,
    fileId: 'f2',
    relativePath: 'documents/b.jpg',
    mimeType: 'image/jpeg',
    originalFileId: 'f3',
    originalPath: 'originals/b.jpg',
  ),
];

const _linked = [
  LinkedTransaction(
    id: 't1',
    title: 'Lunch with team',
    occurredOn: '2026-12-17',
    amountMinor: 1060,
    currencyCode: 'MYR',
  ),
];

DocumentDetail _detail({
  LedgerDocument? document,
  List<LinkedTransaction> linked = _linked,
}) =>
    DocumentDetail(
      document: document ?? _doc(),
      pages: _pages,
      linkedTransactions: linked,
    );

class _FakeDocuments implements DocumentRepository {
  final deleted = <String>[];
  final restored = <String>[];
  Result<void> deleteResult = const Result.ok(null);

  @override
  Future<Result<void>> delete(String id) async {
    deleted.add(id);
    return deleteResult;
  }

  @override
  Future<Result<LedgerDocument>> restore(String id) async {
    restored.add(id);
    return Result.ok(_doc());
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeExporter implements DocumentExporter {
  final calls = <String>[];
  final cleaned = <File>[];
  Object? failWith;

  @override
  Future<File> exportPdf(DocumentDetail detail) async {
    calls.add('pdf');
    if (failWith != null) throw failWith!;
    return File('/tmp/none/receipt.pdf');
  }

  @override
  Future<List<File>> exportImages(DocumentDetail detail) async {
    calls.add('images');
    if (failWith != null) throw failWith!;
    return [File('/tmp/none/1.jpg'), File('/tmp/none/2.jpg')];
  }

  @override
  Future<void> cleanUp(List<File> files) async => cleaned.addAll(files);
}

class _FakeSharer implements FileSharer {
  final shared = <String>[];

  @override
  Future<void> shareFiles(List<File> files, {String? subject}) async {
    shared.addAll([for (final f in files) f.path]);
  }
}

Future<void> _pump(
  WidgetTester tester,
  Stream<DocumentDetail?> detail, {
  _FakeDocuments? documents,
  _FakeExporter? exporter,
  _FakeSharer? sharer,
}) async {
  tester.view.physicalSize = const Size(800, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final overrides = <Override>[
    documentDetailProvider.overrideWith((ref, id) => detail),
    // The store never loads, so page thumbnails stay as plain icons.
    fileStoreProvider.overrideWith((ref) => Completer<FileStore>().future),
    if (documents != null)
      documentRepositoryProvider.overrideWithValue(documents),
    if (exporter != null)
      documentExporterProvider.overrideWith((ref) async => exporter),
    if (sharer != null) fileSharerProvider.overrideWithValue(sharer),
  ];
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (_, __) => const Scaffold(body: Text('home')),
      ),
      GoRoute(
        path: '/document/:id',
        builder: (_, state) =>
            DocumentDetailScreen(documentId: state.pathParameters['id']!),
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: overrides,
      child: MaterialApp.router(theme: _theme, routerConfig: router),
    ),
  );
  unawaited(router.push('/document/d1'));
  await tester.pumpAndSettle();
}

void main() {
  group('showing a document', () {
    testWidgets('lists its details', (tester) async {
      await _pump(tester, Stream.value(_detail()));
      expect(find.text('Kedai Ali'), findsWidgets);
      expect(find.text('Receipt'), findsOneWidget);
      expect(find.text('INV-1'), findsOneWidget);
      expect(
        find.text(formatShortDate(DateTime(2026, 12, 17))),
        findsWidgets,
      );
      expect(find.text('Subtotal'), findsOneWidget);
      expect(find.text('Tax'), findsOneWidget);
      expect(find.text('Total'), findsOneWidget);
      expect(find.text('Read automatically (82% confidence)'), findsOneWidget);
      expect(find.text('for lunch'), findsOneWidget);
    });

    testWidgets('shows a dash for what was not read', (tester) async {
      await _pump(
        tester,
        Stream.value(
          _detail(
            document: _doc(
              merchant: null,
              ocr: OcrStatus.none,
              confidence: null,
              full: false,
            ),
          ),
        ),
      );
      // The title falls back to the document type.
      expect(find.text('Receipt'), findsWidgets);
      expect(find.text('-'), findsWidgets);
      expect(find.text('Not run'), findsOneWidget);
    });

    for (final (status, label) in [
      (OcrStatus.pending, 'In progress'),
      (OcrStatus.failed, 'Failed'),
      (OcrStatus.manual, 'Entered by hand'),
    ]) {
      testWidgets('text recognition: $label', (tester) async {
        await _pump(
          tester,
          Stream.value(
            _detail(document: _doc(ocr: status, confidence: null)),
          ),
        );
        expect(find.text(label), findsOneWidget);
      });
    }

    testWidgets('lists the pages and marks an edited one', (tester) async {
      await _pump(tester, Stream.value(_detail()));
      expect(find.text('Page 1'), findsOneWidget);
      expect(find.text('Page 2'), findsOneWidget);
      expect(find.text('image/jpeg'), findsOneWidget);
      expect(find.text('Edited (original kept)'), findsOneWidget);
    });

    testWidgets('lists the transactions it is attached to', (tester) async {
      await _pump(tester, Stream.value(_detail()));
      expect(find.text('Lunch with team'), findsOneWidget);
      expect(find.text('Not attached to a transaction'), findsNothing);
    });

    testWidgets('says so when it is attached to nothing', (tester) async {
      await _pump(tester, Stream.value(_detail(linked: const [])));
      expect(find.text('Not attached to a transaction'), findsOneWidget);
    });

    testWidgets('a document that is gone says so', (tester) async {
      await _pump(tester, Stream.value(null));
      expect(find.text('This document no longer exists.'), findsOneWidget);
    });

    testWidgets('a failure to load says so', (tester) async {
      await _pump(tester, Stream.error(StateError('x')));
      expect(find.text('The document could not be loaded.'), findsOneWidget);
    });

    testWidgets('shows a loader until the document arrives', (tester) async {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            documentDetailProvider
                .overrideWith((ref, id) => const Stream.empty()),
          ],
          child: MaterialApp(
            theme: _theme,
            home: const DocumentDetailScreen(documentId: 'd1'),
          ),
        ),
      );
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
    });
  });

  group('deleting', () {
    testWidgets('asks first, and Cancel keeps the document', (tester) async {
      final documents = _FakeDocuments();
      await _pump(tester, Stream.value(_detail()), documents: documents);
      await tester.tap(find.byTooltip('Delete'));
      await tester.pumpAndSettle();
      expect(find.text('Delete document?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(documents.deleted, isEmpty);
      expect(find.text('Kedai Ali'), findsWidgets);
    });

    testWidgets('confirming deletes, leaves the screen and offers Undo',
        (tester) async {
      final documents = _FakeDocuments();
      await _pump(tester, Stream.value(_detail()), documents: documents);
      await tester.tap(find.byTooltip('Delete'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      expect(documents.deleted, ['d1']);
      expect(find.text('home'), findsOneWidget);
      expect(find.text('Document deleted'), findsOneWidget);

      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(documents.restored, ['d1']);
    });

    testWidgets('a failure shows a message and stays', (tester) async {
      final documents = _FakeDocuments()
        ..deleteResult = const Result.err(StorageFailure('disk'));
      await _pump(tester, Stream.value(_detail()), documents: documents);
      await tester.tap(find.byTooltip('Delete'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      expect(find.text('Could not delete the document.'), findsOneWidget);
      expect(find.text('home'), findsNothing);
    });
  });

  group('sharing', () {
    Future<void> choose(WidgetTester tester, String item) async {
      await tester.tap(find.byTooltip('Share'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(item));
      await tester.pumpAndSettle();
    }

    testWidgets('as a PDF shares one file and removes the copy',
        (tester) async {
      final exporter = _FakeExporter();
      final sharer = _FakeSharer();
      await _pump(
        tester,
        Stream.value(_detail()),
        exporter: exporter,
        sharer: sharer,
      );
      await choose(tester, 'Share as PDF');
      expect(exporter.calls, ['pdf']);
      expect(sharer.shared, ['/tmp/none/receipt.pdf']);
      expect(exporter.cleaned.map((f) => f.path), ['/tmp/none/receipt.pdf']);
    });

    testWidgets('as images shares every page', (tester) async {
      final exporter = _FakeExporter();
      final sharer = _FakeSharer();
      await _pump(
        tester,
        Stream.value(_detail()),
        exporter: exporter,
        sharer: sharer,
      );
      await choose(tester, 'Share images');
      expect(exporter.calls, ['images']);
      expect(sharer.shared, ['/tmp/none/1.jpg', '/tmp/none/2.jpg']);
      expect(exporter.cleaned, hasLength(2));
    });

    testWidgets('a page that cannot be a PDF suggests images', (tester) async {
      final exporter = _FakeExporter()..failWith = const FormatException('x');
      final sharer = _FakeSharer();
      await _pump(
        tester,
        Stream.value(_detail()),
        exporter: exporter,
        sharer: sharer,
      );
      await choose(tester, 'Share as PDF');
      expect(
        find.text(
          'This page type cannot be put in a PDF. Share the images instead.',
        ),
        findsOneWidget,
      );
      expect(sharer.shared, isEmpty);
    });

    testWidgets('any other failure shows a message', (tester) async {
      final exporter = _FakeExporter()..failWith = StateError('x');
      await _pump(
        tester,
        Stream.value(_detail()),
        exporter: exporter,
        sharer: _FakeSharer(),
      );
      await choose(tester, 'Share images');
      expect(find.text('Could not share the document.'), findsOneWidget);
    });
  });
}
