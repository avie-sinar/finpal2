import 'package:finance_planner/core/theme/app_theme.dart';
import 'package:finance_planner/core/theme/appearance_settings.dart';
import 'package:finance_planner/features/commitments/presentation/commitment_documents_section.dart';
import 'package:finance_planner/features/documents/data/document_providers.dart';
import 'package:finance_planner/features/documents/domain/document_models.dart';
import 'package:finance_planner/features/documents/presentation/missing_files_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

final ThemeData _theme = AppTheme.build(
  const AppearanceSettings(),
  Brightness.light,
);

LedgerDocument _doc(String id, String? merchant) => LedgerDocument(
  id: id,
  kind: DocumentKind.bill,
  currencyCode: 'MYR',
  ocrStatus: OcrStatus.none,
  pageCount: 1,
  linkedTransactionCount: 0,
  createdAt: 0,
  merchant: merchant,
  documentDate: '2026-12-01',
);

Future<void> _pump(WidgetTester tester, Widget home, List<Override> overrides) {
  tester.view.physicalSize = const Size(800, 2000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  return tester
      .pumpWidget(
        ProviderScope(
          overrides: overrides,
          child: MaterialApp(
            theme: _theme,
            home: Scaffold(body: home),
          ),
        ),
      )
      .then((_) => tester.pumpAndSettle());
}

void main() {
  group('MissingFilesScreen', () {
    testWidgets('says so when nothing is missing', (tester) async {
      await _pump(tester, const MissingFilesScreen(), [
        missingFilesProvider.overrideWith((ref) async => const []),
      ]);
      expect(find.text('All files are present.'), findsOneWidget);
    });

    testWidgets('lists the documents with missing files', (tester) async {
      await _pump(tester, const MissingFilesScreen(), [
        missingFilesProvider.overrideWith(
          (ref) async => const [
            MissingFile(
              documentId: 'd1',
              kind: DocumentKind.receipt,
              merchant: 'Kedai Ali',
              pageNo: 2,
              part: MissingPart.page,
            ),
            MissingFile(
              documentId: 'd2',
              kind: DocumentKind.bill,
              pageNo: 1,
              part: MissingPart.thumbnail,
            ),
          ],
        ),
      ]);
      expect(find.text('Kedai Ali'), findsOneWidget);
      expect(find.text('Page 2 · Page image'), findsOneWidget);
      expect(find.text('Unnamed bill'), findsOneWidget);
      expect(find.text('Page 1 · Thumbnail'), findsOneWidget);
    });
  });

  group('CommitmentDocumentsSection', () {
    testWidgets('shows attached documents and the attach button', (
      tester,
    ) async {
      await _pump(
        tester,
        const CommitmentDocumentsSection(commitmentId: 'c1'),
        [
          commitmentDocumentsProvider(
            'c1',
          ).overrideWith((ref) => Stream.value([_doc('d1', 'TNB')])),
        ],
      );
      expect(find.text('Documents'), findsOneWidget);
      expect(find.text('TNB'), findsOneWidget);
      expect(find.byTooltip('Detach'), findsOneWidget);
      expect(find.text('Attach a document'), findsOneWidget);
    });

    testWidgets('the picker offers only documents not yet attached', (
      tester,
    ) async {
      await _pump(
        tester,
        const CommitmentDocumentsSection(commitmentId: 'c1'),
        [
          commitmentDocumentsProvider(
            'c1',
          ).overrideWith((ref) => Stream.value([_doc('d1', 'TNB')])),
          documentPickerProvider.overrideWith(
            (ref) => Stream.value([_doc('d1', 'TNB'), _doc('d2', 'Unifi')]),
          ),
        ],
      );
      await tester.tap(find.text('Attach a document'));
      await tester.pumpAndSettle();
      expect(find.text('Unifi'), findsOneWidget);
      // TNB shows once: in the section behind, not in the picker.
      expect(find.text('TNB'), findsOneWidget);
    });

    testWidgets('the picker says when there is nothing to attach', (
      tester,
    ) async {
      await _pump(
        tester,
        const CommitmentDocumentsSection(commitmentId: 'c1'),
        [
          commitmentDocumentsProvider(
            'c1',
          ).overrideWith((ref) => Stream.value(const <LedgerDocument>[])),
          documentPickerProvider.overrideWith(
            (ref) => Stream.value(const <LedgerDocument>[]),
          ),
        ],
      );
      await tester.tap(find.text('Attach a document'));
      await tester.pumpAndSettle();
      expect(find.text('No documents to attach.'), findsOneWidget);
    });
  });
}
