import 'dart:async';

import 'package:finance_planner/app/router/app_router.dart';
import 'package:finance_planner/core/dates/local_date.dart';
import 'package:finance_planner/core/errors/result.dart';
import 'package:finance_planner/core/money/money.dart';
import 'package:finance_planner/core/theme/app_theme.dart';
import 'package:finance_planner/core/theme/appearance_settings.dart';
import 'package:finance_planner/features/accounts/data/account_repository.dart';
import 'package:finance_planner/features/accounts/domain/finance_account.dart';
import 'package:finance_planner/features/categories/data/category_repository.dart';
import 'package:finance_planner/features/categories/domain/category.dart';
import 'package:finance_planner/features/documents/data/document_providers.dart';
import 'package:finance_planner/features/documents/data/document_repository.dart';
import 'package:finance_planner/features/documents/data/file_store.dart';
import 'package:finance_planner/features/documents/data/receipt_save_service.dart';
import 'package:finance_planner/features/documents/data/scan_providers.dart';
import 'package:finance_planner/features/documents/data/scan_session.dart';
import 'package:finance_planner/features/documents/domain/document_models.dart';
import 'package:finance_planner/features/documents/domain/receipt_draft.dart';
import 'package:finance_planner/features/documents/presentation/receipt_review_screen.dart';
import 'package:finance_planner/features/foundation/data/profile_repository.dart';
import 'package:finance_planner/features/transactions/data/transaction_repository.dart';
import 'package:finance_planner/features/transactions/domain/transaction_input.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

final ThemeData _theme =
    AppTheme.build(const AppearanceSettings(), Brightness.light);

const _page = StagedFile(
  id: 'f1',
  tempPath: '/tmp/none/a.jpg',
  relativePath: 'documents/a.jpg',
  sha256: 'abc',
  sizeBytes: 3,
  mimeType: 'image/jpeg',
  role: 'page',
);

ScanSession _session() => ScanSession(
      pages: const [_page],
      draft: ReceiptDraft(
        kind: DocumentKind.receipt,
        currencyCode: 'MYR',
        merchant: 'KEDAI ALI',
        date: DateTime(2026, 12, 17),
        documentNumber: 'R-77',
        subtotalMinor: 1150,
        taxMinor: 100,
        totalMinor: 1250,
        paymentMethod: 'Cash',
        items: const [
          DraftItem(
              name: 'Nasi lemak', quantityMilli: 1000, unitPriceMinor: 600),
          DraftItem(name: 'Teh', quantityMilli: 1000, unitPriceMinor: 650),
        ],
      ),
      check: const {DraftField.total, DraftField.date, DraftField.items},
      warnings: const ['Some pages could not be read.'],
      ocrStatus: OcrStatus.done,
    );

class _Seeded extends ScanSessionNotifier {
  _Seeded(this.session);

  final ScanSession? session;

  @override
  ScanSession? build() => session;
}

FinanceAccount _account(String id, String name, String currency) =>
    FinanceAccount(
      id: id,
      name: name,
      type: AccountType.cash,
      currencyCode: currency,
      openingBalance: Money(0, currencyCode: currency),
      sortOrder: 0,
      isArchived: false,
    );

const _categories = [
  FinanceCategory(
    id: 'food',
    name: 'Groceries',
    kind: CategoryKind.expense,
    sortOrder: 0,
    isDefault: true,
  ),
  FinanceCategory(
    id: 'snacks',
    name: 'Snacks',
    kind: CategoryKind.expense,
    parentId: 'food',
    sortOrder: 1,
    isDefault: false,
  ),
  FinanceCategory(
    id: 'pay',
    name: 'Salary',
    kind: CategoryKind.income,
    sortOrder: 2,
    isDefault: true,
  ),
];

class _FakeDocuments implements DocumentRepository {
  List<DuplicateMatch> matches = [];

  @override
  Future<List<DuplicateMatch>> findDuplicates(DuplicateQuery query) async =>
      matches;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeSave implements ReceiptSaveService {
  final documents = <DocumentInput>[];
  final transactions = <TransactionInput?>[];
  Result<SavedReceipt>? next;

  @override
  Future<Result<SavedReceipt>> save({
    required DocumentInput document,
    required List<StagedFile> pages,
    List<StagedFile?>? originals,
    TransactionInput? transaction,
  }) async {
    documents.add(document);
    transactions.add(transaction);
    return next ??
        Result.ok(
          SavedReceipt(
            document: const LedgerDocument(
              id: 'd9',
              kind: DocumentKind.receipt,
              currencyCode: 'MYR',
              ocrStatus: OcrStatus.done,
              pageCount: 1,
              linkedTransactionCount: 1,
              createdAt: 0,
            ),
            transactionId: 't9',
          ),
        );
  }
}

class _FakeStore implements FileStore {
  final discarded = <String>[];

  @override
  Future<void> discard(StagedFile staged) async => discarded.add(staged.id);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeTransactions implements TransactionRepository {
  @override
  Future<int?> latestExchangeRateMicro(String currencyCode) async => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Env {
  final documents = _FakeDocuments();
  final saver = _FakeSave();
  final store = _FakeStore();
  late final ProviderContainer container;
}

Future<_Env> _pump(
  WidgetTester tester, {
  ScanSession? session,
  List<FinanceAccount>? accounts,
}) async {
  tester.view.physicalSize = const Size(800, 4200);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final env = _Env();
  final accountList = accounts ?? [_account('a1', 'Cash', 'MYR')];
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (_, __) => const Scaffold(body: Text('home')),
      ),
      GoRoute(
        path: AppRoutes.reviewReceipt,
        builder: (_, __) => const ReceiptReviewScreen(),
      ),
      GoRoute(
        path: '/document/:id',
        builder: (_, __) => const Scaffold(body: Text('document page')),
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        scanSessionProvider.overrideWith(() => _Seeded(session)),
        defaultCurrencyProvider.overrideWith((ref) async => 'MYR'),
        accountsWithBalancesProvider.overrideWith(
          (ref) => Stream.value([
            for (final a in accountList)
              AccountBalance(
                account: a,
                balance: Money(0, currencyCode: a.currencyCode),
              ),
          ]),
        ),
        categoriesProvider.overrideWith((ref) => Stream.value(_categories)),
        documentRepositoryProvider.overrideWithValue(env.documents),
        receiptSaveServiceProvider.overrideWithValue(env.saver),
        fileStoreProvider.overrideWith((ref) async => env.store),
        transactionRepositoryProvider.overrideWithValue(_FakeTransactions()),
      ],
      child: MaterialApp.router(theme: _theme, routerConfig: router),
    ),
  );
  env.container = ProviderScope.containerOf(
    tester.element(find.byType(MaterialApp)),
  );
  unawaited(router.push(AppRoutes.reviewReceipt));
  await tester.pumpAndSettle();
  return env;
}

Finder _field(String label) => find.widgetWithText(TextField, label);

String _text(WidgetTester tester, String label) =>
    tester.widget<TextField>(_field(label)).controller!.text;

Future<void> _save(WidgetTester tester) async {
  await tester.tap(find.text('Save'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('with nothing scanned it says so', (tester) async {
    await _pump(tester);
    expect(find.text('Nothing to review.'), findsOneWidget);
  });

  group('what was read', () {
    testWidgets('fills in the form', (tester) async {
      await _pump(tester, session: _session());
      expect(_text(tester, 'Merchant'), 'KEDAI ALI');
      expect(_text(tester, 'Document number'), 'R-77');
      expect(_text(tester, 'Subtotal (MYR)'), '11.50');
      expect(_text(tester, 'Tax (MYR)'), '1.00');
      expect(_text(tester, 'Total (MYR)'), '12.50');
      expect(
          find.text(formatShortDate(DateTime(2026, 12, 17))), findsOneWidget);
      expect(find.text('Nasi lemak'), findsOneWidget);
      expect(find.text('Teh'), findsOneWidget);
      expect(find.text('Cash (MYR)'), findsOneWidget);
      expect(find.text('Some pages could not be read.'), findsOneWidget);
    });

    testWidgets('marks only what needs a second look', (tester) async {
      await _pump(tester, session: _session());
      expect(find.text('Please check'), findsOneWidget);
      expect(find.text('Date (please check)'), findsOneWidget);
      expect(find.text('(suggestions, please check)'), findsOneWidget);
    });

    testWidgets('a blank date says it was not read', (tester) async {
      final base = _session();
      await _pump(
        tester,
        session: ScanSession(
          pages: base.pages,
          draft: ReceiptDraft.blank(currencyCode: 'MYR'),
          check: const {},
          warnings: const [],
          ocrStatus: OcrStatus.failed,
        ),
      );
      expect(find.text('Not read'), findsOneWidget);
      expect(_text(tester, 'Merchant'), isEmpty);
      expect(_text(tester, 'Total (MYR)'), isEmpty);
    });
  });

  group('saving', () {
    testWidgets('records the receipt as an expense and opens it',
        (tester) async {
      final env = await _pump(tester, session: _session());
      await _save(tester);

      final document = env.saver.documents.single;
      expect(document.merchant, 'KEDAI ALI');
      expect(document.documentNumber, 'R-77');
      expect(document.documentDate, DateTime(2026, 12, 17));
      expect(document.totalMinor, 1250);
      final transaction = env.saver.transactions.single!;
      expect(transaction.accountId, 'a1');
      expect(transaction.title, 'KEDAI ALI');
      expect(transaction.categoryId, isNull);
      expect(find.text('document page'), findsOneWidget);
      expect(find.text('Receipt saved'), findsOneWidget);
      expect(env.container.read(scanSessionProvider), isNull);
    });

    testWidgets('edits made on screen are what gets saved', (tester) async {
      final env = await _pump(tester, session: _session());
      await tester.enterText(_field('Merchant'), 'Kedai Ali Sdn Bhd');
      await tester.enterText(_field('Total (MYR)'), '13.00');
      await _save(tester);
      expect(env.saver.documents.single.merchant, 'Kedai Ali Sdn Bhd');
      expect(env.saver.documents.single.totalMinor, 1300);
    });

    testWidgets('can keep just the document', (tester) async {
      final env = await _pump(tester, session: _session());
      await tester.tap(find.text('Record as expense'));
      await tester.pumpAndSettle();
      expect(find.text('Account'), findsNothing);
      await _save(tester);
      expect(env.saver.documents, hasLength(1));
      expect(env.saver.transactions.single, isNull);
    });

    testWidgets('offers expense categories, subcategories included',
        (tester) async {
      final env = await _pump(tester, session: _session());
      await tester.tap(find.text('No category'));
      await tester.pumpAndSettle();
      expect(find.text('Groceries > Snacks'), findsOneWidget);
      expect(find.text('Salary'), findsNothing);
      await tester.tap(find.text('Groceries').last);
      await tester.pumpAndSettle();
      await _save(tester);
      expect(env.saver.transactions.single!.categoryId, 'food');
    });

    testWidgets('a bad amount is reported and nothing is saved',
        (tester) async {
      final env = await _pump(tester, session: _session());
      await tester.enterText(_field('Total (MYR)'), 'abc');
      await _save(tester);
      expect(find.text('Total is not a valid amount'), findsOneWidget);
      expect(env.saver.documents, isEmpty);
    });

    testWidgets('items can be added and removed', (tester) async {
      final env = await _pump(tester, session: _session());
      expect(find.byTooltip('Remove item'), findsNWidgets(2));
      await tester.tap(find.byTooltip('Remove item').first);
      await tester.pumpAndSettle();
      expect(find.byTooltip('Remove item'), findsOneWidget);
      expect(find.text('Nasi lemak'), findsNothing);

      await tester.tap(find.text('Add item'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Remove item'), findsNWidgets(2));
      await _save(tester);
      // The new row has no price yet (item 2 now).
      expect(find.text('Item 2 needs a price'), findsOneWidget);
      expect(env.saver.documents, isEmpty);
    });

    testWidgets('without an account it asks for one', (tester) async {
      final env = await _pump(tester, session: _session(), accounts: []);
      expect(
        find.text('Create an account first (More > Accounts).'),
        findsOneWidget,
      );
      await _save(tester);
      expect(
        find.text('Choose an account, or turn off "Record as expense"'),
        findsOneWidget,
      );
      expect(env.saver.documents, isEmpty);
    });

    testWidgets('an account in another currency needs an exchange rate',
        (tester) async {
      final env = await _pump(
        tester,
        session: _session(),
        accounts: [_account('a2', 'Dollar wallet', 'USD')],
      );
      expect(find.text('1 USD = ? MYR'), findsOneWidget);
      expect(find.text('Total (USD)'), findsOneWidget);
      await _save(tester);
      expect(
        find.text('Enter a rate with up to 6 decimal places'),
        findsOneWidget,
      );
      expect(env.saver.documents, isEmpty);

      await tester.enterText(_field('1 USD = ? MYR'), '4.5');
      await _save(tester);
      expect(env.saver.transactions.single!.exchangeRateMicro, 4500000);
    });

    testWidgets('a failed save keeps everything and shows why', (tester) async {
      final env = await _pump(tester, session: _session());
      env.saver.next =
          const Result.err(ValidationFailure('Could not save the receipt'));
      await _save(tester);
      expect(find.text('Could not save the receipt'), findsOneWidget);
      expect(find.text('Save'), findsOneWidget);
      expect(find.text('document page'), findsNothing);
      expect(env.container.read(scanSessionProvider), isNotNull);
    });
  });

  group('possible duplicates', () {
    final match = DuplicateMatch(
      const LedgerDocument(
        id: 'old',
        kind: DocumentKind.receipt,
        currencyCode: 'MYR',
        ocrStatus: OcrStatus.done,
        pageCount: 1,
        linkedTransactionCount: 0,
        createdAt: 0,
        merchant: 'Kedai Ali',
        documentDate: '2026-12-17',
      ),
      DuplicateReason.sameDetails,
    );

    testWidgets('Cancel saves nothing', (tester) async {
      final env = await _pump(tester, session: _session());
      env.documents.matches = [match];
      await _save(tester);
      expect(find.text('Possible duplicate'), findsOneWidget);
      expect(
        find.text('Kedai Ali, 2026-12-17 (Same merchant, date and total)'),
        findsOneWidget,
      );
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(env.saver.documents, isEmpty);
      expect(find.text('Save'), findsOneWidget);
    });

    testWidgets('Save anyway saves it', (tester) async {
      final env = await _pump(tester, session: _session());
      env.documents.matches = [match];
      await _save(tester);
      await tester.tap(find.text('Save anyway'));
      await tester.pumpAndSettle();
      expect(env.saver.documents, hasLength(1));
      expect(find.text('document page'), findsOneWidget);
    });
  });

  group('leaving', () {
    testWidgets('asks first, and Cancel stays', (tester) async {
      final env = await _pump(tester, session: _session());
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.text('Discard this receipt?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.text('Review receipt'), findsOneWidget);
      expect(env.store.discarded, isEmpty);
      expect(env.container.read(scanSessionProvider), isNotNull);
    });

    testWidgets('Discard removes the scanned files and goes back',
        (tester) async {
      final env = await _pump(tester, session: _session());
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Discard'));
      await tester.pumpAndSettle();
      expect(env.store.discarded, ['f1']);
      expect(env.container.read(scanSessionProvider), isNull);
      expect(find.text('home'), findsOneWidget);
    });
  });
}
