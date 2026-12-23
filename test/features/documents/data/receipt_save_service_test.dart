import 'dart:convert';
import 'dart:io';

import 'package:finance_planner/core/errors/result.dart';
import 'package:finance_planner/features/categories/domain/category.dart';
import 'package:finance_planner/features/documents/data/document_repository.dart';
import 'package:finance_planner/features/documents/data/file_store.dart';
import 'package:finance_planner/features/documents/data/receipt_save_service.dart';
import 'package:finance_planner/features/documents/domain/document_models.dart';
import 'package:finance_planner/features/transactions/domain/ledger_transaction.dart';
import 'package:finance_planner/features/transactions/domain/transaction_input.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/test_database.dart';

void main() {
  late TestEnv env;
  late Directory dir;
  late FileStore store;
  late DocumentRepository documents;
  late ReceiptSaveService service;
  var counter = 0;

  setUp(() async {
    env = await TestEnv.seeded();
    dir = Directory.systemTemp.createTempSync('receipt_save_test');
    store = FileStore(dir);
    documents = DocumentRepository(env.db, () async => store);
    service = ReceiptSaveService(env.transactions, documents);
  });

  tearDown(() async {
    await env.close();
    dir.deleteSync(recursive: true);
  });

  Future<StagedFile> page() => store.stageBytes(
    utf8.encode('page ${counter++}'),
    mimeType: 'image/jpeg',
  );

  const document = DocumentInput(
    kind: DocumentKind.receipt,
    merchant: 'Kedai Ali',
    totalMinor: 1250,
  );

  Future<TransactionInput> expense({int amount = 1250}) async =>
      TransactionInput(
        title: 'Kedai Ali',
        type: TxType.expense,
        occurredOn: DateTime(2026, 12, 17),
        accountId: await env.accountId('Cash'),
        categoryId: await env.categoryId('Groceries', CategoryKind.expense),
        manualAmountMinor: amount,
      );

  Future<int> count(String sql) async {
    final row = await env.db.customSelect(sql).getSingle();
    return row.read<int>('c');
  }

  test('saves the document and its linked expense', () async {
    final p = await page();
    final saved = expectOk(
      await service.save(
        document: document,
        pages: [p],
        transaction: await expense(),
      ),
    );

    expect(saved.transactionId, isNotNull);
    expect(saved.document.linkedTransactionCount, 1);
    expect(saved.document.pageCount, 1);
    expect(store.resolve(p.relativePath).existsSync(), isTrue);
    final tx = await env.transactions.getById(saved.transactionId!);
    expect(tx!.amount.minorUnits, 1250);
  });

  test('can save the document alone', () async {
    final saved = expectOk(
      await service.save(document: document, pages: [await page()]),
    );
    expect(saved.transactionId, isNull);
    expect(saved.document.linkedTransactionCount, 0);
    expect(
      await count(
        'SELECT COUNT(*) AS c FROM transactions WHERE deleted_at IS NULL',
      ),
      0,
    );
  });

  test('a rejected expense saves nothing and keeps the staged files', () async {
    final p = await page();
    final failure = expectErr(
      await service.save(
        document: document,
        pages: [p],
        transaction: await expense(amount: 0),
      ),
    );
    expect(failure, isA<ValidationFailure>());
    expect(await count('SELECT COUNT(*) AS c FROM documents'), 0);
    expect(File(p.tempPath).existsSync(), isTrue, reason: 'retry possible');
  });

  test('a failed document save removes the expense it just created', () async {
    final p = await page();
    File(p.tempPath).deleteSync();

    final failure = expectErr(
      await service.save(
        document: document,
        pages: [p],
        transaction: await expense(),
      ),
    );

    expect(failure, isA<StorageFailure>());
    expect(await count('SELECT COUNT(*) AS c FROM documents'), 0);
    expect(
      await count(
        'SELECT COUNT(*) AS c FROM transactions WHERE deleted_at IS NULL',
      ),
      0,
    );
  });

  test('a rejected document keeps the staged files for a retry', () async {
    final p = await page();
    final failure = expectErr(
      await service.save(
        document: const DocumentInput(
          kind: DocumentKind.receipt,
          totalMinor: -5,
        ),
        pages: [p],
      ),
    );
    expect(failure, isA<ValidationFailure>());
    expect(File(p.tempPath).existsSync(), isTrue);
  });

  test(
    'the duplicate check sees a receipt saved through the service',
    () async {
      final p = await page();
      expectOk(await service.save(document: document, pages: [p]));
      final matches = await documents.findDuplicates(
        DuplicateQuery(contentHash: p.sha256),
      );
      expect(matches, hasLength(1));
    },
  );
}
