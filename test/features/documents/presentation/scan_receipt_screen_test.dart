import 'dart:async';
import 'dart:io';

import 'package:finance_planner/app/router/app_router.dart';
import 'package:finance_planner/core/theme/app_theme.dart';
import 'package:finance_planner/core/theme/appearance_settings.dart';
import 'package:finance_planner/features/documents/data/capture_service.dart';
import 'package:finance_planner/features/documents/data/file_store.dart';
import 'package:finance_planner/features/documents/data/scan_pipeline.dart';
import 'package:finance_planner/features/documents/data/scan_providers.dart';
import 'package:finance_planner/features/documents/data/scan_session.dart';
import 'package:finance_planner/features/documents/domain/document_models.dart';
import 'package:finance_planner/features/documents/domain/receipt_draft.dart';
import 'package:finance_planner/features/documents/presentation/scan_receipt_screen.dart';
import 'package:finance_planner/features/foundation/data/profile_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

final ThemeData _theme =
    AppTheme.build(const AppearanceSettings(), Brightness.light);

class _FakeCapture implements ReceiptCaptureService {
  _FakeCapture(this.files);

  List<File> files;
  final sources = <CaptureSource>[];

  @override
  Future<List<File>> capture(CaptureSource source) async {
    sources.add(source);
    return files;
  }
}

class _FakePipeline implements ScanPipeline {
  Future<ScanResult> Function()? onProcess;
  final processed = <List<String>>[];
  final pdfs = <String>[];
  final currencies = <String>[];

  static ScanResult result() => ScanResult(
        pages: const [
          StagedFile(
            id: 'f1',
            tempPath: '/tmp/none/a.jpg',
            relativePath: 'documents/a.jpg',
            sha256: 'abc',
            sizeBytes: 3,
            mimeType: 'image/jpeg',
            role: 'page',
          ),
        ],
        draft: const ReceiptDraft(
          kind: DocumentKind.receipt,
          currencyCode: 'MYR',
          merchant: 'KEDAI ALI',
          totalMinor: 1250,
        ),
        check: const {DraftField.date},
        warnings: const [],
        ocrStatus: OcrStatus.done,
      );

  @override
  Future<ScanResult> process(
    List<File> images, {
    required String currencyCode,
    DateTime? today,
  }) {
    processed.add([for (final f in images) f.path]);
    currencies.add(currencyCode);
    return onProcess?.call() ?? Future.value(result());
  }

  @override
  Future<ScanResult> processPdf(
    File pdf, {
    required String currencyCode,
    DateTime? today,
  }) {
    pdfs.add(pdf.path);
    currencies.add(currencyCode);
    return onProcess?.call() ?? Future.value(result());
  }
}

class _FakeProfiles implements ProfileRepository {
  @override
  Future<String> defaultCurrency() async => 'MYR';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<GoRouter> _pump(
  WidgetTester tester, {
  required _FakeCapture capture,
  required _FakePipeline pipeline,
}) async {
  final overrides = <Override>[
    receiptCaptureServiceProvider.overrideWithValue(capture),
    scanPipelineProvider.overrideWith((ref) async => pipeline),
    profileRepositoryProvider.overrideWithValue(_FakeProfiles()),
  ];
  final router = GoRouter(
    routes: [
      GoRoute(path: '/', builder: (_, __) => const Text('home')),
      GoRoute(
        path: AppRoutes.scanReceipt,
        builder: (_, __) => const ScanReceiptScreen(),
      ),
      GoRoute(
        path: AppRoutes.reviewReceipt,
        builder: (_, __) => const Text('review screen'),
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
  unawaited(router.push(AppRoutes.scanReceipt));
  await tester.pumpAndSettle();
  return router;
}

ProviderContainer _container(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(ScanReceiptScreen)));

void main() {
  testWidgets(
      'offers the four ways to add a receipt and says nothing is '
      'uploaded', (tester) async {
    await _pump(
      tester,
      capture: _FakeCapture([]),
      pipeline: _FakePipeline(),
    );
    expect(find.text('Scan'), findsOneWidget);
    expect(find.text('Take a photo'), findsOneWidget);
    expect(find.text('Choose from gallery'), findsOneWidget);
    expect(find.text('Import a PDF'), findsOneWidget);
    expect(
      find.text('Text is read on your phone. Nothing is uploaded.'),
      findsOneWidget,
    );
  });

  testWidgets('a photo is read, handed to the review screen and opened',
      (tester) async {
    final capture = _FakeCapture([File('/tmp/none/a.jpg')]);
    final pipeline = _FakePipeline();
    await _pump(tester, capture: capture, pipeline: pipeline);
    final container = _container(tester);

    await tester.tap(find.text('Take a photo'));
    await tester.pumpAndSettle();

    expect(capture.sources, [CaptureSource.camera]);
    expect(pipeline.processed, [
      ['/tmp/none/a.jpg'],
    ]);
    expect(pipeline.currencies, ['MYR']);
    expect(find.text('review screen'), findsOneWidget);
    final session = container.read(scanSessionProvider)!;
    expect(session.draft.merchant, 'KEDAI ALI');
    expect(session.draft.totalMinor, 1250);
    expect(session.check, {DraftField.date});
    expect(session.pages, hasLength(1));
  });

  testWidgets('each option asks the capture service for its source',
      (tester) async {
    final capture = _FakeCapture([]);
    await _pump(tester, capture: capture, pipeline: _FakePipeline());
    for (final label in [
      'Scan',
      'Take a photo',
      'Choose from gallery',
      'Import a PDF',
    ]) {
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }
    expect(capture.sources, CaptureSource.values);
  });

  testWidgets('cancelling leaves the screen as it was', (tester) async {
    final pipeline = _FakePipeline();
    await _pump(tester, capture: _FakeCapture([]), pipeline: pipeline);
    final container = _container(tester);
    await tester.tap(find.text('Take a photo'));
    await tester.pumpAndSettle();
    expect(pipeline.processed, isEmpty);
    expect(container.read(scanSessionProvider), isNull);
    expect(find.text('Take a photo'), findsOneWidget);
    expect(find.text('review screen'), findsNothing);
  });

  testWidgets('a PDF goes through the PDF path', (tester) async {
    final pipeline = _FakePipeline();
    await _pump(
      tester,
      capture: _FakeCapture([File('/tmp/none/Bill.PDF')]),
      pipeline: pipeline,
    );
    await tester.tap(find.text('Import a PDF'));
    await tester.pumpAndSettle();
    expect(pipeline.pdfs, ['/tmp/none/Bill.PDF']);
    expect(pipeline.processed, isEmpty);
    expect(find.text('review screen'), findsOneWidget);
  });

  testWidgets('shows a progress message while the receipt is being read',
      (tester) async {
    final gate = Completer<ScanResult>();
    final pipeline = _FakePipeline()..onProcess = () => gate.future;
    await _pump(
      tester,
      capture: _FakeCapture([File('/tmp/none/a.jpg')]),
      pipeline: pipeline,
    );
    await tester.tap(find.text('Take a photo'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Reading the receipt on this device...'), findsOneWidget);
    expect(find.text('Take a photo'), findsNothing);

    gate.complete(_FakePipeline.result());
    await tester.pumpAndSettle();
    expect(find.text('review screen'), findsOneWidget);
  });

  group('when reading fails', () {
    Future<void> failWith(WidgetTester tester, Object error) async {
      final pipeline = _FakePipeline()..onProcess = () => throw error;
      await _pump(
        tester,
        capture: _FakeCapture([File('/tmp/none/a.jpg')]),
        pipeline: pipeline,
      );
      final container = _container(tester);
      await tester.tap(find.text('Take a photo'));
      await tester.pumpAndSettle();
      expect(container.read(scanSessionProvider), isNull);
      expect(find.text('review screen'), findsNothing);
      // The options are back, so the user can try again.
      expect(find.text('Take a photo'), findsOneWidget);
    }

    testWidgets('a PDF with too many pages', (tester) async {
      await failWith(tester, const FormatException('More than 10 pages'));
      expect(
        find.text('That PDF has too many pages (up to 10).'),
        findsOneWidget,
      );
    });

    testWidgets('an unsupported file type', (tester) async {
      await failWith(tester, const FormatException('Unsupported file type'));
      expect(
        find.text('That file type is not supported. Use a photo or a PDF.'),
        findsOneWidget,
      );
    });

    testWidgets('anything else', (tester) async {
      await failWith(tester, StateError('boom'));
      expect(
        find.text('The image could not be read. Please try again.'),
        findsOneWidget,
      );
    });
  });
}
