import 'package:drift/drift.dart' show Variable;
import 'package:drift/native.dart';
import 'package:finance_planner/core/database/app_database.dart';
import 'package:flutter_test/flutter_test.dart';

/// Opens a database that already looks like schema 1 (only the two tables the
/// 1 -> 2 step touches or references, in their version 1 shape) so drift runs
/// the real upgrade path.
AppDatabase openAtVersion1() => AppDatabase(
      NativeDatabase.memory(
        setup: (raw) {
          raw.execute('PRAGMA foreign_keys = ON');
          raw.execute('PRAGMA user_version = 1');
          raw.execute('CREATE TABLE app_files (id TEXT NOT NULL PRIMARY KEY)');
          raw.execute(
            'CREATE TABLE document_pages ('
            'id TEXT NOT NULL PRIMARY KEY, '
            'created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL, '
            'deleted_at INTEGER NULL, rev INTEGER NOT NULL DEFAULT 1, '
            'document_id TEXT NOT NULL, page_no INTEGER NOT NULL, '
            'file_id TEXT NOT NULL, thumbnail_file_id TEXT NULL)',
          );
          raw.execute("INSERT INTO app_files (id) VALUES ('f1')");
          raw.execute(
            'INSERT INTO document_pages '
            '(id, created_at, updated_at, document_id, page_no, file_id) '
            "VALUES ('p1', 1, 1, 'd1', 1, 'f1')",
          );
        },
      ),
    );

void main() {
  test('1 -> 2 adds original_file_id and keeps existing pages', () async {
    final db = openAtVersion1();
    addTearDown(db.close);

    final columns = await db
        .customSelect("SELECT name FROM pragma_table_info('document_pages')")
        .get();
    expect(
      columns.map((r) => r.read<String>('name')),
      contains('original_file_id'),
    );

    final page = await db
        .customSelect(
            'SELECT id, file_id, original_file_id FROM document_pages')
        .getSingle();
    expect(page.read<String>('id'), 'p1');
    expect(page.read<String>('file_id'), 'f1');
    expect(page.readNullable<String>('original_file_id'), isNull);
  });

  test('the new column is a real foreign key', () async {
    final db = openAtVersion1();
    addTearDown(db.close);

    await db.customStatement(
      "UPDATE document_pages SET original_file_id = 'f1' WHERE id = 'p1'",
    );
    await expectLater(
      db.customStatement(
        "UPDATE document_pages SET original_file_id = 'missing' "
        "WHERE id = 'p1'",
      ),
      throwsA(isA<Object>()),
    );
    // RESTRICT: the referenced file cannot be removed while a page uses it.
    await expectLater(
      db.customStatement("DELETE FROM app_files WHERE id = 'f1'"),
      throwsA(isA<Object>()),
    );
    final rows = await db.customSelect(
      'SELECT COUNT(*) AS c FROM document_pages WHERE original_file_id = ?',
      variables: [Variable.withString('f1')],
    ).getSingle();
    expect(rows.read<int>('c'), 1);
  });

  test('a new database has the column and the same foreign key', () async {
    final db = AppDatabase(
      NativeDatabase.memory(
        setup: (raw) => raw.execute('PRAGMA foreign_keys = ON'),
      ),
    );
    addTearDown(db.close);
    final columns = await db
        .customSelect("SELECT name FROM pragma_table_info('document_pages')")
        .get();
    expect(
      columns.map((r) => r.read<String>('name')),
      contains('original_file_id'),
    );
    final fks = await db
        .customSelect(
            "SELECT \"from\" FROM pragma_foreign_key_list('document_pages')")
        .get();
    expect(
      fks.map((r) => r.read<String>('from')),
      containsAll(['document_id', 'file_id', 'original_file_id']),
    );
  });
}
