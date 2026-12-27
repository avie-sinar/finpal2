import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show Variable;
import 'package:finance_planner/core/errors/result.dart';
import 'package:finance_planner/features/categories/domain/category.dart';
import 'package:finance_planner/features/documents/data/document_repository.dart';
import 'package:finance_planner/features/documents/data/file_store.dart';
import 'package:finance_planner/features/documents/domain/document_models.dart';
import 'package:finance_planner/features/transactions/domain/ledger_transaction.dart';
import 'package:finance_planner/features/transactions/domain/transaction_input.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/test_database.dart';

void main() {
  late TestEnv env;
  late Directory dir;
  late FileStore store;
  late DocumentRepository repo;
  var counter = 0;

  setUp(() async {
    env = await TestEnv.seeded();
    dir = Directory.systemTemp.createTempSync('document_repo_test');
    store = FileStore(dir);
    repo = DocumentRepository(env.db, () async => store);
  });

  tearDown(() async {
    await env.close();
    dir.deleteSync(recursive: true);
  });

  Future<StagedFile> page([String? content]) => store.stageBytes(
    utf8.encode(content ?? 'page ${counter++}'),
    mimeType: 'image/jpeg',
  );

  DocumentInput input({
    String? merchant = 'Kedai Ali',
    String? number,
    DateTime? date,
    int? total = 1250,
    DocumentKind kind = DocumentKind.receipt,
    String? notes,
  }) => DocumentInput(
    kind: kind,
    merchant: merchant,
    documentNumber: number,
    documentDate: date ?? DateTime(2026, 12, 17),
    totalMinor: total,
    notes: notes,
  );

  Future<LedgerDocument> create([
    DocumentInput? doc,
    List<StagedFile>? pages,
  ]) async =>
      expectOk(await repo.create(doc ?? input(), pages ?? [await page()]));

  Future<String> makeTransaction() async {
    final cash = await env.accountId('Cash');
    final category = await env.categoryId('Groceries', CategoryKind.expense);
    return expectOk(
      await env.transactions.create(
        TransactionInput(
          title: 'Market',
          type: TxType.expense,
          occurredOn: DateTime(2026, 12, 17),
          accountId: cash,
          categoryId: category,
          manualAmountMinor: 1250,
        ),
      ),
    );
  }

  Future<List<LedgerDocument>> list([
    DocumentFilter filter = const DocumentFilter(),
  ]) => repo.watch(filter).first;

  Future<int> count(String sql) async {
    final row = await env.db.customSelect(sql).getSingle();
    return row.read<int>('c');
  }

  group('create', () {
    test('stores the document, its pages and their files', () async {
      final p1 = await page('one');
      final p2 = await page('two');
      final doc = await create(input(number: 'R-1'), [p1, p2]);

      expect(doc.merchant, 'Kedai Ali');
      expect(doc.documentDate, '2026-12-17');
      expect(doc.pageCount, 2);
      expect(doc.linkedTransactionCount, 0);
      expect(doc.contentHash, combinedContentHash([p1.sha256, p2.sha256]));

      final detail = (await repo.get(doc.id))!;
      expect(detail.pages.map((p) => p.pageNo), [1, 2]);
      expect(detail.pages.first.relativePath, p1.relativePath);
      expect(store.resolve(p1.relativePath).existsSync(), isTrue);
      expect(store.resolve(p2.relativePath).existsSync(), isTrue);
      expect(File(p1.tempPath).existsSync(), isFalse);
      expect(await count('SELECT COUNT(*) AS c FROM app_files'), 2);
    });

    test('keeps the untouched original next to an edited page', () async {
      final original = await store.stageBytes(
        utf8.encode('original photo'),
        mimeType: 'image/jpeg',
        role: 'original',
      );
      final cropped = await page('cropped copy');
      final plain = await page('plain page');
      final doc = expectOk(
        await repo.create(
          input(),
          [cropped, plain],
          originals: [original, null],
        ),
      );

      expect(doc.pageCount, 2);
      expect(
        doc.contentHash,
        combinedContentHash([original.sha256, plain.sha256]),
      );
      final pages = (await repo.get(doc.id))!.pages;
      expect(pages[0].isEdited, isTrue);
      expect(pages[0].relativePath, cropped.relativePath);
      expect(pages[0].originalPath, original.relativePath);
      expect(pages[1].isEdited, isFalse);
      expect(store.resolve(original.relativePath).existsSync(), isTrue);
      expect(store.resolve(cropped.relativePath).existsSync(), isTrue);
      expect(await count('SELECT COUNT(*) AS c FROM app_files'), 3);
    });

    test('rejects originals that do not match the pages', () async {
      final p1 = await page();
      final o1 = await page();
      expect(
        expectErr(await repo.create(input(), [p1], originals: [o1, null])),
        isA<ValidationFailure>(),
      );
      expect(File(o1.tempPath).existsSync(), isFalse, reason: 'discarded');
    });

    test('a vanished original leaves nothing behind', () async {
      final original = await page('orig');
      final cropped = await page('crop');
      File(original.tempPath).deleteSync();
      expect(
        expectErr(await repo.create(input(), [cropped], originals: [original])),
        isA<StorageFailure>(),
      );
      expect(await count('SELECT COUNT(*) AS c FROM app_files'), 0);
      expect(await count('SELECT COUNT(*) AS c FROM document_pages'), 0);
      expect(store.resolve(cropped.relativePath).existsSync(), isFalse);
    });

    test('a single page uses the file hash as the content hash', () async {
      final p = await page('solo');
      final doc = await create(input(), [p]);
      expect(doc.contentHash, p.sha256);
    });

    test('trims text and turns blank text into null', () async {
      final doc = await create(
        input(merchant: '  Kedai Ali  ', notes: '   ', number: ''),
      );
      expect(doc.merchant, 'Kedai Ali');
      expect(doc.notes, isNull);
      expect(doc.documentNumber, isNull);
    });

    test('can attach to a transaction in the same save', () async {
      final tx = await makeTransaction();
      final p = await page();
      final doc = expectOk(await repo.create(input(), [p], transactionId: tx));
      expect(doc.linkedTransactionCount, 1);
      expect((await repo.get(doc.id))!.linkedTransactions.single.id, tx);
    });

    test('rejects no pages, bad data and a missing transaction', () async {
      expect(
        expectErr(await repo.create(input(), const [])),
        isA<ValidationFailure>(),
      );
      final p1 = await page();
      expect(
        expectErr(await repo.create(input(total: -1), [p1])),
        isA<ValidationFailure>(),
      );
      expect(File(p1.tempPath).existsSync(), isFalse, reason: 'discarded');
      final p2 = await page();
      expect(
        expectErr(await repo.create(input(), [p2], transactionId: 'nope')),
        isA<NotFoundFailure>(),
      );
      expect(await count('SELECT COUNT(*) AS c FROM documents'), 0);
      expect(await count('SELECT COUNT(*) AS c FROM app_files'), 0);
    });

    test('leaves nothing behind when a staged file has vanished', () async {
      final good = await page('good');
      final lost = await page('lost');
      File(lost.tempPath).deleteSync();

      final failure = expectErr(await repo.create(input(), [good, lost]));

      expect(failure, isA<StorageFailure>());
      expect(await count('SELECT COUNT(*) AS c FROM documents'), 0);
      expect(await count('SELECT COUNT(*) AS c FROM document_pages'), 0);
      expect(await count('SELECT COUNT(*) AS c FROM app_files'), 0);
      expect(store.resolve(good.relativePath).existsSync(), isFalse);
      expect(File(good.tempPath).existsSync(), isFalse);
    });
  });

  group('list and search', () {
    test('orders by document date, newest first, undated last', () async {
      await create(input(merchant: 'Old', date: DateTime(2026, 1, 1)));
      await create(input(merchant: 'New', date: DateTime(2026, 12, 1)));
      await create(
        const DocumentInput(kind: DocumentKind.other, merchant: 'Undated'),
        [await page()],
      );
      expect((await list()).map((d) => d.merchant), ['New', 'Old', 'Undated']);
    });

    test('searches merchant, number and notes, matching % literally', () async {
      await create(input(merchant: 'Kedai Ali', number: 'INV-77'));
      await create(input(merchant: '100% Fresh', notes: 'birthday cake'));
      expect((await list(const DocumentFilter(query: 'ali'))).length, 1);
      expect((await list(const DocumentFilter(query: 'inv-77'))).length, 1);
      expect((await list(const DocumentFilter(query: 'birthday'))).length, 1);
      expect((await list(const DocumentFilter(query: '%'))).length, 1);
      expect((await list(const DocumentFilter(query: 'zzz'))).length, 0);
    });

    test('search finds totals and understands comparisons', () async {
      await create(input(merchant: 'Small', total: 1250));
      await create(input(merchant: 'Big', total: 50000));
      Future<List<String?>> find(String q) async => (await list(
        DocumentFilter(query: q),
      )).map((d) => d.merchant).toList();

      expect(await find('12.50'), ['Small']);
      expect(await find('500'), ['Big']);
      expect(await find('<20'), ['Small']);
      expect(await find('<=12.50'), ['Small']);
      expect(await find('>=500'), ['Big']);
      expect(await find('>12.50'), ['Big']);
      expect(await find('10..600'), unorderedEquals(['Small', 'Big']));
      expect(await find('>1000'), isEmpty);
    });

    test('filters by kind, date range and unlinked', () async {
      final tx = await makeTransaction();
      await create(input(merchant: 'A', date: DateTime(2026, 11, 5)));
      await create(
        input(
          merchant: 'B',
          kind: DocumentKind.bill,
          date: DateTime(2026, 12, 5),
        ),
      );
      expectOk(
        await repo.create(input(merchant: 'C', date: DateTime(2026, 12, 9)), [
          await page(),
        ], transactionId: tx),
      );

      expect(
        (await list(
          const DocumentFilter(kind: DocumentKind.bill),
        )).single.merchant,
        'B',
      );
      final december = await list(
        DocumentFilter(from: DateTime(2026, 12, 1), to: DateTime(2026, 12, 31)),
      );
      expect(december.map((d) => d.merchant).toSet(), {'B', 'C'});
      final unlinked = await list(const DocumentFilter(unlinkedOnly: true));
      expect(unlinked.map((d) => d.merchant).toSet(), {'A', 'B'});
    });

    test('respects the limit', () async {
      for (var i = 0; i < 3; i++) {
        await create();
      }
      expect((await list(const DocumentFilter(limit: 2))).length, 2);
    });
  });

  group('update', () {
    test('changes fields and bumps the revision', () async {
      final doc = await create();
      final updated = expectOk(
        await repo.update(doc.id, input(merchant: 'Renamed', total: 999)),
      );
      expect(updated.merchant, 'Renamed');
      expect(updated.totalMinor, 999);
      final row = await env.db
          .customSelect(
            'SELECT rev FROM documents WHERE id = ?',
            variables: [Variable.withString(doc.id)],
          )
          .getSingle();
      expect(row.read<int>('rev'), 2);
    });

    test('fails for an unknown document', () async {
      expect(
        expectErr(await repo.update('nope', input())),
        isA<NotFoundFailure>(),
      );
    });
  });

  group('links', () {
    test('link is idempotent and unlink detaches without deleting', () async {
      final tx = await makeTransaction();
      final doc = await create();
      expectOk(await repo.linkTransaction(doc.id, tx));
      expectOk(await repo.linkTransaction(doc.id, tx));
      expect((await repo.get(doc.id))!.linkedTransactions.length, 1);

      await repo.unlinkTransaction(doc.id, tx);
      expect((await repo.get(doc.id))!.linkedTransactions, isEmpty);
      expect(await env.transactions.getById(tx), isNotNull);

      expectOk(await repo.linkTransaction(doc.id, tx));
      expect((await repo.get(doc.id))!.linkedTransactions.length, 1);
    });

    test('rejects unknown ids', () async {
      final doc = await create();
      expect(
        expectErr(await repo.linkTransaction(doc.id, 'nope')),
        isA<NotFoundFailure>(),
      );
      expect(
        expectErr(await repo.linkTransaction('nope', 'nope')),
        isA<NotFoundFailure>(),
      );
    });

    test('a deleted transaction no longer counts as linked', () async {
      final tx = await makeTransaction();
      final doc = expectOk(
        await repo.create(input(), [await page()], transactionId: tx),
      );
      expectOk(await env.transactions.softDelete(tx));
      expect((await repo.get(doc.id))!.document.linkedTransactionCount, 0);
    });
  });

  group('delete and restore', () {
    test(
      'delete hides the document but never touches its transaction',
      () async {
        final tx = await makeTransaction();
        final doc = expectOk(
          await repo.create(input(), [await page()], transactionId: tx),
        );
        expectOk(await repo.delete(doc.id));

        expect(await list(), isEmpty);
        expect(await repo.get(doc.id), isNull);
        expect(await env.transactions.getById(tx), isNotNull);
        expect(expectErr(await repo.delete(doc.id)), isA<NotFoundFailure>());
      },
    );

    test('restore brings back the pages and links removed with it', () async {
      final tx = await makeTransaction();
      final doc = expectOk(
        await repo.create(input(), [
          await page('a'),
          await page('b'),
        ], transactionId: tx),
      );
      expectOk(await repo.delete(doc.id));
      final restored = expectOk(await repo.restore(doc.id));

      expect(restored.pageCount, 2);
      expect(restored.linkedTransactionCount, 1);
      expect((await list()).length, 1);
    });

    test(
      'a link removed before the delete stays removed after restore',
      () async {
        final tx = await makeTransaction();
        final doc = expectOk(
          await repo.create(input(), [await page()], transactionId: tx),
        );
        await Future<void>.delayed(const Duration(milliseconds: 2));
        await repo.unlinkTransaction(doc.id, tx);
        await Future<void>.delayed(const Duration(milliseconds: 2));
        expectOk(await repo.delete(doc.id));
        final restored = expectOk(await repo.restore(doc.id));
        expect(restored.linkedTransactionCount, 0);
      },
    );

    test('restore fails for a document that is not deleted', () async {
      final doc = await create();
      expect(expectErr(await repo.restore(doc.id)), isA<NotFoundFailure>());
    });

    test('files stay on disk after delete', () async {
      final p = await page();
      final doc = await create(input(), [p]);
      expectOk(await repo.delete(doc.id));
      expect(store.resolve(p.relativePath).existsSync(), isTrue);
    });
  });

  group('duplicates', () {
    test('finds the same file by hash', () async {
      final p = await page('same bytes');
      final first = await create(input(merchant: 'A'), [p]);
      final again = await page('same bytes');
      final matches = await repo.findDuplicates(
        DuplicateQuery(contentHash: again.sha256),
      );
      expect(matches.single.document.id, first.id);
      expect(matches.single.reason, DuplicateReason.sameFile);
    });

    test(
      'finds same merchant, date and total, ignoring case and spaces',
      () async {
        await create(input(merchant: 'Kedai Ali', total: 1250));
        final matches = await repo.findDuplicates(
          DuplicateQuery(
            merchant: '  kedai ali ',
            documentDate: DateTime(2026, 12, 17),
            totalMinor: 1250,
          ),
        );
        expect(matches.single.reason, DuplicateReason.sameDetails);
      },
    );

    test('a different total is not a duplicate', () async {
      await create(input(total: 1250));
      final matches = await repo.findDuplicates(
        DuplicateQuery(
          merchant: 'Kedai Ali',
          documentDate: DateTime(2026, 12, 17),
          totalMinor: 1251,
        ),
      );
      expect(matches, isEmpty);
    });

    test('finds same document number from the same merchant only', () async {
      await create(input(number: 'INV-1'));
      final same = await repo.findDuplicates(
        const DuplicateQuery(merchant: 'kedai ali', documentNumber: 'inv-1'),
      );
      expect(same.single.reason, DuplicateReason.sameNumber);
      final other = await repo.findDuplicates(
        const DuplicateQuery(merchant: 'Other Shop', documentNumber: 'INV-1'),
      );
      expect(other, isEmpty);
    });

    test('reports each document once, with its strongest reason', () async {
      final p = await page('dup');
      await create(input(number: 'N-1'), [p]);
      final matches = await repo.findDuplicates(
        DuplicateQuery(
          contentHash: p.sha256,
          merchant: 'Kedai Ali',
          documentNumber: 'N-1',
          documentDate: DateTime(2026, 12, 17),
          totalMinor: 1250,
        ),
      );
      expect(matches.length, 1);
      expect(matches.single.reason, DuplicateReason.sameFile);
    });

    test('ignores deleted documents and the excluded one', () async {
      final doc = await create();
      final query = DuplicateQuery(
        merchant: 'Kedai Ali',
        documentDate: DateTime(2026, 12, 17),
        totalMinor: 1250,
      );
      expect(
        await repo.findDuplicates(
          DuplicateQuery(
            merchant: query.merchant,
            documentDate: query.documentDate,
            totalMinor: query.totalMinor,
            excludeId: doc.id,
          ),
        ),
        isEmpty,
      );
      expectOk(await repo.delete(doc.id));
      expect(await repo.findDuplicates(query), isEmpty);
    });
  });

  group('reconcileFiles', () {
    test(
      'keeps files of live and deleted documents, removes orphans',
      () async {
        final live = await page('live');
        final gone = await page('gone');
        await create(input(), [live]);
        final deleted = await create(input(), [gone]);
        expectOk(await repo.delete(deleted.id));

        final orphan = await page('orphan');
        await store.commit(orphan);

        final report = await repo.reconcileFiles(grace: Duration.zero);

        expect(report.removedOrphans, 1);
        expect(report.missing, isEmpty);
        expect(store.resolve(live.relativePath).existsSync(), isTrue);
        expect(store.resolve(gone.relativePath).existsSync(), isTrue);
        expect(store.resolve(orphan.relativePath).existsSync(), isFalse);
      },
    );

    test('reports a registered file that is missing', () async {
      final p = await page();
      await create(input(), [p]);
      store.resolve(p.relativePath).deleteSync();
      final report = await repo.reconcileFiles(grace: Duration.zero);
      expect(report.missing, [p.relativePath]);
    });
  });

  test('pages of one imported PDF share a single original file', () async {
    final pages = [await page('p1'), await page('p2')];
    final original = await store.stageBytes(
      utf8.encode('%PDF shared'),
      mimeType: 'application/pdf',
      role: 'original',
    );
    final doc = expectOk(
      await repo.create(input(), pages, originals: [original, original]),
    );
    final files = await env.db
        .customSelect('SELECT COUNT(*) AS c FROM app_files')
        .getSingle();
    expect(files.read<int>('c'), 3);
    final detail = (await repo.get(doc.id))!;
    expect(detail.document.contentHash, original.sha256);
    expect(store.resolve(pages[0].relativePath).existsSync(), isTrue);
  });

  group('flags', () {
    DocumentInput flagged(String merchant, Set<DocumentFlag> flags) =>
        DocumentInput(
          kind: DocumentKind.receipt,
          merchant: merchant,
          documentDate: DateTime(2026, 12, 17),
          totalMinor: 100,
          flags: flags,
        );

    test('are saved, listed and changed', () async {
      final doc = await create(
        flagged('Shop', {DocumentFlag.warranty, DocumentFlag.tax}),
      );
      expect(doc.flags, {DocumentFlag.warranty, DocumentFlag.tax});

      expectOk(await repo.setFlags(doc.id, {DocumentFlag.favourite}));
      final detail = (await repo.get(doc.id))!;
      expect(detail.document.flags, {DocumentFlag.favourite});
    });

    test('a filter needs every chosen flag', () async {
      await create(flagged('A', {DocumentFlag.warranty}));
      await create(
        flagged('B', {DocumentFlag.warranty, DocumentFlag.returnPolicy}),
      );
      await create(flagged('C', const {}));

      final warranty = await repo
          .watch(const DocumentFilter(flags: {DocumentFlag.warranty}))
          .first;
      expect(warranty.map((d) => d.merchant), unorderedEquals(['A', 'B']));

      final both = await repo
          .watch(
            const DocumentFilter(
              flags: {DocumentFlag.warranty, DocumentFlag.returnPolicy},
            ),
          )
          .first;
      expect(both.map((d) => d.merchant), ['B']);
    });

    test('masks round-trip and ignore unknown bits', () {
      final all = DocumentFlag.values.toSet();
      expect(flagsFromMask(flagsToMask(all)), all);
      expect(flagsFromMask(1 << 20), isEmpty);
      expect(
        {for (final f in DocumentFlag.values) f.bit}.length,
        DocumentFlag.values.length,
      );
    });
  });

  group('own labels', () {
    DocumentInput withLabels(String merchant, Set<String> labelIds) =>
        DocumentInput(
          kind: DocumentKind.receipt,
          merchant: merchant,
          documentDate: DateTime(2026, 12, 17),
          totalMinor: 100,
          labelIds: labelIds,
        );

    Future<String> label(String name) async =>
        expectOk(await repo.createLabel(name)).id;

    test('a name is trimmed, required and unique ignoring case', () async {
      final a = expectOk(await repo.createLabel('  Gadgets  '));
      expect(a.name, 'Gadgets');
      expect((await repo.createLabel('gadgets')).isOk, isFalse);
      expect((await repo.createLabel('   ')).isOk, isFalse);
      expect((await repo.createLabel('x' * 41)).isOk, isFalse);
    });

    test('are saved with a document and read back by name', () async {
      final b = await label('Business');
      final g = await label('Gadgets');
      final doc = await create(withLabels('Shop', {g, b}));
      expect(doc.labels.map((l) => l.name), ['Business', 'Gadgets']);

      expectOk(await repo.update(doc.id, withLabels('Shop', {b})));
      expect((await repo.labelIdsOf(doc.id)), {b});
      expect((await repo.get(doc.id))!.document.labels.single.name, 'Business');
    });

    test('a filter needs every chosen label', () async {
      final b = await label('Business');
      final g = await label('Gadgets');
      await create(withLabels('A', {b}));
      await create(withLabels('B', {b, g}));
      await create(withLabels('C', const {}));
      final both = await repo.watch(DocumentFilter(labelIds: {b, g})).first;
      expect(both.map((d) => d.merchant), ['B']);
      final one = await repo.watch(DocumentFilter(labelIds: {b})).first;
      expect(one.map((d) => d.merchant), unorderedEquals(['A', 'B']));
    });

    test('searching a label word finds own and built-in labels', () async {
      final g = await label('Gadgets');
      await create(withLabels('A', {g}));
      await create(
        DocumentInput(
          kind: DocumentKind.receipt,
          merchant: 'B',
          documentDate: DateTime(2026, 12, 17),
          totalMinor: 100,
          flags: {DocumentFlag.warranty},
        ),
      );
      await create(withLabels('C', const {}));
      final own = await repo.watch(const DocumentFilter(query: 'gadg')).first;
      expect(own.map((d) => d.merchant), ['A']);
      final built = await repo
          .watch(const DocumentFilter(query: 'warrant'))
          .first;
      expect(built.map((d) => d.merchant), ['B']);
    });

    test('renaming changes it everywhere; deleting takes it off', () async {
      final g = await label('Gadgets');
      final doc = await create(withLabels('A', {g}));
      expectOk(await repo.renameLabel(g, 'Tech'));
      expect((await repo.get(doc.id))!.document.labels.single.name, 'Tech');

      expectOk(await repo.deleteLabel(g));
      expect((await repo.get(doc.id))!.document.labels, isEmpty);
      expect(await repo.watchLabels().first, isEmpty);
      // The name can be used again.
      expect((await repo.createLabel('Tech')).isOk, isTrue);
    });
  });

  group('warranty and return dates', () {
    DateTime day(int offset) {
      final now = DateTime.now();
      return DateTime(now.year, now.month, now.day + offset);
    }

    DocumentInput dated(
      String merchant, {
      Set<DocumentFlag> flags = const {},
      DateTime? warranty,
      DateTime? returnBy,
    }) => DocumentInput(
      kind: DocumentKind.receipt,
      merchant: merchant,
      documentDate: DateTime(2026, 12, 17),
      totalMinor: 100,
      flags: flags,
      warrantyUntil: warranty,
      returnBy: returnBy,
    );

    test('are kept only while their label is on', () async {
      final doc = await create(
        dated(
          'Shop',
          flags: {DocumentFlag.warranty},
          warranty: DateTime(2027, 3, 12),
          returnBy: DateTime(2027, 1, 5),
        ),
      );
      expect(doc.warrantyUntil, '2027-03-12');
      expect(doc.returnBy, isNull);
      expect(doc.deadlines.single.flag, DocumentFlag.warranty);

      // Taking the label off drops the date.
      final updated = expectOk(
        await repo.update(
          doc.id,
          dated('Shop', warranty: DateTime(2027, 3, 12)),
        ),
      );
      expect(updated.warrantyUntil, isNull);
      expect(updated.deadlines, isEmpty);
    });

    test('expiring soon and expired filters', () async {
      await create(
        dated('Soon', flags: {DocumentFlag.warranty}, warranty: day(10)),
      );
      await create(
        dated('Later', flags: {DocumentFlag.warranty}, warranty: day(200)),
      );
      await create(
        dated('Gone', flags: {DocumentFlag.returnPolicy}, returnBy: day(-3)),
      );
      await create(dated('None'));

      final soon = await repo
          .watch(const DocumentFilter(expiry: DocumentExpiry.soon))
          .first;
      expect(soon.map((d) => d.merchant), ['Soon']);
      final passed = await repo
          .watch(const DocumentFilter(expiry: DocumentExpiry.passed))
          .first;
      expect(passed.map((d) => d.merchant), ['Gone']);
    });

    test('deadline candidates for reminders', () async {
      await create(
        dated(
          'Shop',
          flags: {DocumentFlag.warranty, DocumentFlag.returnPolicy},
          warranty: day(40),
          returnBy: day(5),
        ),
      );
      final found = await repo.deadlineCandidates(from: day(0), to: day(30));
      expect(found, hasLength(1));
      expect(found.single.isWarranty, isFalse);
      expect(found.single.title, 'Shop');
    });

    test('status is soon within 30 days, passed before today', () {
      DeadlineStatus status(int offset) => DocumentDeadline(
        flag: DocumentFlag.warranty,
        date: day(offset),
      ).statusOn(DateTime.now());
      expect(status(-1), DeadlineStatus.passed);
      expect(status(0), DeadlineStatus.soon);
      expect(status(30), DeadlineStatus.soon);
      expect(status(31), DeadlineStatus.later);
    });
  });

  group('changing labels in bulk', () {
    DocumentInput base(String merchant, {Set<DocumentFlag> flags = const {}}) =>
        DocumentInput(
          kind: DocumentKind.receipt,
          merchant: merchant,
          documentDate: DateTime(2026, 12, 17),
          totalMinor: 100,
          flags: flags,
        );

    test('adds and removes built-in and own labels', () async {
      final own = expectOk(await repo.createLabel('Gadgets')).id;
      final a = await create(base('A', flags: {DocumentFlag.tax}));
      final b = await create(base('B'));

      final added = expectOk(
        await repo.changeLabels(
          [a.id, b.id],
          addFlags: {DocumentFlag.warranty},
          addLabelIds: {own},
        ),
      );
      expect(added, 2);
      final afterAdd = (await repo.get(a.id))!.document;
      expect(afterAdd.flags, {DocumentFlag.tax, DocumentFlag.warranty});
      expect(afterAdd.labels.single.name, 'Gadgets');
      expect((await repo.get(b.id))!.document.flags, {DocumentFlag.warranty});

      // Nothing new to add: no document changes.
      expect(
        expectOk(await repo.changeLabels([a.id], addFlags: {DocumentFlag.tax})),
        0,
      );

      expectOk(
        await repo.changeLabels(
          [a.id, b.id],
          removeFlags: {DocumentFlag.warranty},
          removeLabelIds: {own},
        ),
      );
      final afterRemove = (await repo.get(a.id))!.document;
      expect(afterRemove.flags, {DocumentFlag.tax});
      expect(afterRemove.labels, isEmpty);
    });

    test('removing a label drops its date', () async {
      final doc = await create(
        DocumentInput(
          kind: DocumentKind.receipt,
          merchant: 'A',
          documentDate: DateTime(2026, 12, 17),
          totalMinor: 100,
          flags: {DocumentFlag.warranty},
          warrantyUntil: DateTime(2027, 3, 12),
        ),
      );
      expect(doc.warrantyUntil, '2027-03-12');
      expectOk(
        await repo.changeLabels([doc.id], removeFlags: {DocumentFlag.warranty}),
      );
      expect((await repo.get(doc.id))!.document.warrantyUntil, isNull);
    });
  });
}
