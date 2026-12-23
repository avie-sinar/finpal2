import 'dart:convert';
import 'dart:io';

import 'package:finance_planner/features/categories/domain/category.dart';
import 'package:finance_planner/features/reports/data/report_exporter.dart';
import 'package:finance_planner/features/reports/data/report_repository.dart';
import 'package:finance_planner/features/reports/data/summary_pdf.dart';
import 'package:finance_planner/features/transactions/domain/ledger_transaction.dart';
import 'package:finance_planner/features/transactions/domain/transaction_input.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/test_database.dart';

void main() {
  late TestEnv env;
  late ReportRepository repo;
  late ReportExporter exporter;
  late Directory dir;
  late String groceries;
  final december = DateTime(2026, 12);

  setUp(() async {
    env = await TestEnv.seeded();
    repo = ReportRepository(env.db, env.profiles);
    dir = Directory.systemTemp.createTempSync('report_export_test');
    exporter = ReportExporter(repo, () async => dir);
    groceries = await env.categoryId('Groceries', CategoryKind.expense);
  });

  tearDown(() async {
    await env.close();
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  Future<void> add(
    int amount, {
    String title = 'x',
    String? notes,
    DateTime? on,
  }) async {
    expectOk(
      await env.transactions.create(
        TransactionInput(
          title: title,
          type: TxType.expense,
          occurredOn: on ?? DateTime(2026, 12, 10),
          accountId: await env.accountId('Cash'),
          categoryId: groceries,
          notes: notes,
          manualAmountMinor: amount,
        ),
      ),
    );
  }

  group('CSV', () {
    test('writes a BOM, the header, and one line per transaction', () async {
      await add(2500, title: 'Lunch, with Sam');
      final out = await exporter.exportTransactionsCsv(
        from: december,
        toExclusive: DateTime(2027),
      );
      expect(out.rowCount, 1);
      final bytes = out.file.readAsBytesSync();
      expect(bytes.take(3), [0xEF, 0xBB, 0xBF]);
      final lines = utf8.decode(bytes.skip(3).toList()).split('\r\n');
      expect(lines.first, startsWith('Date,Title,Type,Category'));
      expect(
        lines[1],
        '2026-12-10,"Lunch, with Sam",expense,Groceries,Cash,,25.00,MYR,'
        '25.00,MYR,',
      );
      expect(lines.last, isEmpty);
    });

    test('keeps non-English text intact', () async {
      await add(100, title: 'Kopi O 咖啡', notes: 'Café');
      final out = await exporter.exportTransactionsCsv(
        from: december,
        toExclusive: DateTime(2027),
      );
      final text = utf8.decode(out.file.readAsBytesSync().skip(3).toList());
      expect(text, contains('Kopi O 咖啡'));
      expect(text, contains('Café'));
    });

    test('a formula typed into a note is neutralised', () async {
      await add(100, notes: '=HYPERLINK("http://x")');
      final out = await exporter.exportTransactionsCsv(
        from: december,
        toExclusive: DateTime(2027),
      );
      final text = utf8.decode(out.file.readAsBytesSync().skip(3).toList());
      expect(text, contains('"\'=HYPERLINK(""http://x"")"'));
    });

    test('names the file after the range, last day included', () async {
      final out = await exporter.exportTransactionsCsv(
        from: december,
        toExclusive: DateTime(2027),
      );
      expect(
        out.file.uri.pathSegments.last,
        'Transactions 2026-12-01 to 2026-12-31.csv',
      );
    });

    test('an empty range still gives a file with the header', () async {
      final out = await exporter.exportTransactionsCsv(
        from: december,
        toExclusive: DateTime(2027),
      );
      expect(out.rowCount, 0);
      final text = utf8.decode(out.file.readAsBytesSync().skip(3).toList());
      expect(text.split('\r\n').where((l) => l.isNotEmpty), hasLength(1));
    });

    test('two exports never overwrite each other', () async {
      final first = await exporter.exportTransactionsCsv(
        from: december,
        toExclusive: DateTime(2027),
      );
      final second = await exporter.exportTransactionsCsv(
        from: december,
        toExclusive: DateTime(2027),
      );
      expect(first.file.path, isNot(second.file.path));
      expect(first.file.existsSync(), isTrue);
    });

    test('cleanUp removes the temporary files', () async {
      final out = await exporter.exportTransactionsCsv(
        from: december,
        toExclusive: DateTime(2027),
      );
      await exporter.cleanUp([out.file]);
      expect(out.file.existsSync(), isFalse);
    });
  });

  group('PDF', () {
    test('writes a PDF file named after the month', () async {
      await add(2500);
      final out = await exporter.exportSummaryPdf(december);
      expect(out.file.uri.pathSegments.last, 'Summary 2026-12.pdf');
      final bytes = out.file.readAsBytesSync();
      expect(ascii.decode(bytes.take(5).toList()), '%PDF-');
      expect(bytes.length, greaterThan(500));
    });

    test('a month with no data still produces a PDF', () async {
      final out = await exporter.exportSummaryPdf(december);
      expect(
        ascii.decode(out.file.readAsBytesSync().take(5).toList()),
        '%PDF-',
      );
    });

    test('many categories still build', () async {
      for (var i = 0; i < 40; i++) {
        final category = expectOk(
          await env.categories.create(
            name: 'Category $i',
            kind: CategoryKind.expense,
          ),
        );
        expectOk(
          await env.transactions.create(
            TransactionInput(
              title: 'x',
              type: TxType.expense,
              occurredOn: DateTime(2026, 12, 10),
              accountId: await env.accountId('Cash'),
              categoryId: category.id,
              manualAmountMinor: 100 + i,
            ),
          ),
        );
      }
      final report = await repo.summary(december);
      final bytes = await buildSummaryPdf(report);
      expect(bytes, isNotEmpty);
    });
  });
}
