import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show Variable;
import 'package:finance_planner/features/categories/domain/category.dart';
import 'package:finance_planner/features/commitments/data/commitment_repository.dart';
import 'package:finance_planner/features/commitments/domain/commitment_models.dart';
import 'package:finance_planner/features/commitments/domain/recurrence.dart';
import 'package:finance_planner/features/documents/data/document_repository.dart';
import 'package:finance_planner/features/documents/data/file_store.dart';
import 'package:finance_planner/features/documents/domain/document_models.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/test_database.dart';

void main() {
  late TestEnv env;
  late Directory dir;
  late FileStore store;
  late DocumentRepository docs;
  late CommitmentRepository commitments;
  var counter = 0;

  setUp(() async {
    env = await TestEnv.seeded();
    dir = Directory.systemTemp.createTempSync('document_links_test');
    store = FileStore(dir);
    docs = DocumentRepository(env.db, () async => store);
    commitments = CommitmentRepository(env.db, env.profiles, env.transactions);
  });

  tearDown(() async {
    await env.close();
    dir.deleteSync(recursive: true);
  });

  Future<LedgerDocument> makeDocument({String merchant = 'TNB'}) async {
    final page = await store.stageBytes(
      utf8.encode('page ${counter++}'),
      mimeType: 'image/jpeg',
    );
    return expectOk(
      await docs.create(
        DocumentInput(
          kind: DocumentKind.bill,
          merchant: merchant,
          documentDate: DateTime(2026, 12, 1),
        ),
        [page],
      ),
    );
  }

  Future<String> makeCommitment() async => expectOk(
    await commitments.create(
      CommitmentInput(
        name: 'Electricity',
        expectedAmountMinor: 15000,
        frequency: CommitmentFrequency.monthly,
        rule: RecurrenceRule.forFrequency(CommitmentFrequency.monthly),
        startDate: DateTime(2026, 12, 25),
        categoryId: await env.categoryId(
          'Subscriptions',
          CategoryKind.commitment,
        ),
      ),
      today: DateTime(2026, 12, 20),
    ),
  );

  group('commitment links', () {
    test('attach, list and detach', () async {
      final doc = await makeDocument();
      final id = await makeCommitment();
      expectOk(await docs.linkCommitment(doc.id, id));
      expect((await docs.watchForCommitment(id).first).single.id, doc.id);
      await docs.unlinkCommitment(doc.id, id);
      expect(await docs.watchForCommitment(id).first, isEmpty);
      // Both still exist.
      expect(await docs.get(doc.id), isNotNull);
      expect(await commitments.get(id), isNotNull);
    });

    test('attaching twice keeps one link', () async {
      final doc = await makeDocument();
      final id = await makeCommitment();
      expectOk(await docs.linkCommitment(doc.id, id));
      expectOk(await docs.linkCommitment(doc.id, id));
      expect(await docs.watchForCommitment(id).first, hasLength(1));
    });

    test('can be attached again after detaching', () async {
      final doc = await makeDocument();
      final id = await makeCommitment();
      expectOk(await docs.linkCommitment(doc.id, id));
      await docs.unlinkCommitment(doc.id, id);
      expectOk(await docs.linkCommitment(doc.id, id));
      expect(await docs.watchForCommitment(id).first, hasLength(1));
    });

    test('refuses unknown documents and commitments', () async {
      final doc = await makeDocument();
      final id = await makeCommitment();
      expect((await docs.linkCommitment('nope', id)).isOk, isFalse);
      expect((await docs.linkCommitment(doc.id, 'nope')).isOk, isFalse);
    });

    test('a deleted document is no longer listed', () async {
      final doc = await makeDocument();
      final id = await makeCommitment();
      expectOk(await docs.linkCommitment(doc.id, id));
      expectOk(await docs.delete(doc.id));
      expect(await docs.watchForCommitment(id).first, isEmpty);
    });

    test('a commitment keeps only its own documents', () async {
      final a = await makeDocument(merchant: 'A');
      await makeDocument(merchant: 'B');
      final id = await makeCommitment();
      expectOk(await docs.linkCommitment(a.id, id));
      final listed = await docs.watchForCommitment(id).first;
      expect(listed.map((d) => d.merchant), ['A']);
    });
  });

  group('findMissingFiles', () {
    Future<List<String>> pathsOf(String documentId) async {
      final rows = await env.db
          .customSelect(
            'SELECT f.relative_path FROM document_pages p '
            'JOIN app_files f ON f.id = p.file_id WHERE p.document_id = ?',
            variables: [Variable.withString(documentId)],
          )
          .get();
      return [for (final r in rows) r.read<String>('relative_path')];
    }

    test('reports nothing when every file is present', () async {
      await makeDocument();
      expect(await docs.findMissingFiles(), isEmpty);
    });

    test(
      'reports a page whose file was removed, and changes nothing',
      () async {
        final doc = await makeDocument(merchant: 'Kedai');
        final ok = await makeDocument(merchant: 'Fine');
        final path = (await pathsOf(doc.id)).single;
        store.resolve(path).deleteSync();

        final missing = await docs.findMissingFiles();
        expect(missing, hasLength(1));
        expect(missing.single.documentId, doc.id);
        expect(missing.single.documentTitle, 'Kedai');
        expect(missing.single.pageNo, 1);
        expect(missing.single.part, MissingPart.page);
        expect(missing.any((m) => m.documentId == ok.id), isFalse);
        // Records are untouched.
        expect(await docs.get(doc.id), isNotNull);
      },
    );

    test('a deleted document is not reported', () async {
      final doc = await makeDocument();
      store.resolve((await pathsOf(doc.id)).single).deleteSync();
      expectOk(await docs.delete(doc.id));
      expect(await docs.findMissingFiles(), isEmpty);
    });
  });
}
