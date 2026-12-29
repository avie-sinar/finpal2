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
      raw.execute('CREATE TABLE documents (id TEXT NOT NULL PRIMARY KEY)');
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
  migrationTo3();
  migrationTo4();
  migrationTo5();
  migrationTo6();
  migrationTo7();
  migrationTo8();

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
          'SELECT id, file_id, original_file_id FROM document_pages',
        )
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
    final rows = await db
        .customSelect(
          'SELECT COUNT(*) AS c FROM document_pages WHERE original_file_id = ?',
          variables: [Variable.withString('f1')],
        )
        .getSingle();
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
          "SELECT \"from\" FROM pragma_foreign_key_list('document_pages')",
        )
        .get();
    expect(
      fks.map((r) => r.read<String>('from')),
      containsAll(['document_id', 'file_id', 'original_file_id']),
    );
  });
}

/// A database that looks like schema 2 with the tables the 2 -> 3 step
/// references, so drift runs the real upgrade path.
AppDatabase openAtVersion2() => AppDatabase(
  NativeDatabase.memory(
    setup: (raw) {
      raw.execute('PRAGMA foreign_keys = ON');
      raw.execute('PRAGMA user_version = 2');
      for (final table in [
        'categories',
        'recurrence_rules',
        'accounts',
        'transactions',
        'documents',
      ]) {
        raw.execute('CREATE TABLE $table (id TEXT NOT NULL PRIMARY KEY)');
      }
    },
  ),
);

void migrationTo3() {
  group('2 -> 3 recurring income', () {
    test('creates both tables and their indexes', () async {
      final db = openAtVersion2();
      addTearDown(db.close);
      final tables = await db
          .customSelect(
            "SELECT name FROM sqlite_master WHERE type = 'table' "
            "AND name IN ('recurring_incomes', 'income_schedules')",
          )
          .get();
      expect(tables, hasLength(2));
      final indexes = await db
          .customSelect(
            "SELECT name FROM sqlite_master WHERE type = 'index' "
            "AND name LIKE '%income_schedules%'",
          )
          .get();
      expect(
        indexes.map((r) => r.read<String>('name')),
        containsAll([
          'uq_income_schedules_due',
          'uq_income_schedules_transaction',
          'idx_income_schedules_due',
        ]),
      );
    });

    test('one live due date per day, and rows keep their parents', () async {
      final db = openAtVersion2();
      addTearDown(db.close);
      await db.customStatement(
        'INSERT INTO recurring_incomes (id, created_at, updated_at, name, '
        'expected_amount_minor, frequency, start_date) '
        "VALUES ('i1', 1, 1, 'Salary', 100, 'monthly', '2026-12-25')",
      );
      Future<void> due(String id) => db.customStatement(
        'INSERT INTO income_schedules (id, created_at, updated_at, '
        'income_id, due_date, expected_amount_minor) '
        "VALUES ('$id', 1, 1, 'i1', '2026-12-25', 100)",
      );
      await due('s1');
      await expectLater(due('s2'), throwsA(isA<Object>()));
      await expectLater(
        db.customStatement(
          'INSERT INTO income_schedules (id, created_at, updated_at, '
          'income_id, due_date, expected_amount_minor) '
          "VALUES ('s3', 1, 1, 'missing', '2027-01-25', 100)",
        ),
        throwsA(isA<Object>()),
      );
    });

    test('a new database has the same tables', () async {
      final db = AppDatabase(
        NativeDatabase.memory(
          setup: (raw) => raw.execute('PRAGMA foreign_keys = ON'),
        ),
      );
      addTearDown(db.close);
      final columns = await db
          .customSelect(
            "SELECT name FROM pragma_table_info('income_schedules')",
          )
          .get();
      expect(
        columns.map((r) => r.read<String>('name')),
        containsAll([
          'income_id',
          'due_date',
          'skipped',
          'received_on',
          'received_amount_minor',
          'transaction_id',
        ]),
      );
    });
  });
}

/// A database that looks like schema 3 with a documents table that has one
/// existing row, so drift runs the real 3 -> 4 upgrade.
AppDatabase openAtVersion3() => AppDatabase(
  NativeDatabase.memory(
    setup: (raw) {
      raw.execute('PRAGMA user_version = 3');
      raw.execute(
        'CREATE TABLE documents ('
        'id TEXT NOT NULL PRIMARY KEY, '
        'created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL, '
        'deleted_at INTEGER NULL, rev INTEGER NOT NULL DEFAULT 1, '
        'kind TEXT NOT NULL)',
      );
      raw.execute(
        'INSERT INTO documents (id, created_at, updated_at, kind) '
        "VALUES ('d1', 1, 1, 'receipt')",
      );
    },
  ),
);

void migrationTo4() {
  group('3 -> 4 document flags', () {
    test('adds flags as 0 to existing documents', () async {
      final db = openAtVersion3();
      addTearDown(db.close);
      final row = await db
          .customSelect(
            'SELECT flags FROM documents WHERE id = ?',
            variables: [Variable.withString('d1')],
          )
          .getSingle();
      expect(row.read<int>('flags'), 0);
    });

    test('a negative value is refused', () async {
      final db = openAtVersion3();
      addTearDown(db.close);
      await expectLater(
        db.customStatement('UPDATE documents SET flags = -1'),
        throwsA(isA<Object>()),
      );
    });
  });
}

void migrationTo5() {
  group('4 -> 5 own document labels', () {
    AppDatabase openAtVersion4() => AppDatabase(
      NativeDatabase.memory(
        setup: (raw) {
          raw.execute('PRAGMA foreign_keys = ON');
          raw.execute('PRAGMA user_version = 4');
          raw.execute('CREATE TABLE documents (id TEXT NOT NULL PRIMARY KEY)');
          raw.execute("INSERT INTO documents (id) VALUES ('d1')");
        },
      ),
    );

    test('creates both tables; a name is unique ignoring case', () async {
      final db = openAtVersion4();
      addTearDown(db.close);
      Future<void> add(String id, String name) => db.customStatement(
        'INSERT INTO document_labels (id, created_at, updated_at, name) '
        "VALUES ('$id', 1, 1, '$name')",
      );
      await add('l1', 'Gadgets');
      await expectLater(add('l2', 'gadgets'), throwsA(isA<Object>()));
    });

    test('links follow their document and label', () async {
      final db = openAtVersion4();
      addTearDown(db.close);
      await db.customStatement(
        'INSERT INTO document_labels (id, created_at, updated_at, name) '
        "VALUES ('l1', 1, 1, 'Gadgets')",
      );
      await db.customStatement(
        'INSERT INTO document_label_links '
        '(id, created_at, updated_at, document_id, label_id) '
        "VALUES ('k1', 1, 1, 'd1', 'l1')",
      );
      await db.customStatement("DELETE FROM documents WHERE id = 'd1'");
      final rows = await db
          .customSelect('SELECT COUNT(*) AS c FROM document_label_links')
          .getSingle();
      expect(rows.read<int>('c'), 0);
    });
  });
}

void migrationTo6() {
  test('5 -> 6 adds warranty and return dates, empty for old rows', () async {
    final db = AppDatabase(
      NativeDatabase.memory(
        setup: (raw) {
          raw.execute('PRAGMA user_version = 5');
          raw.execute('CREATE TABLE documents (id TEXT NOT NULL PRIMARY KEY)');
          raw.execute("INSERT INTO documents (id) VALUES ('d1')");
        },
      ),
    );
    addTearDown(db.close);
    final row = await db
        .customSelect('SELECT warranty_until, return_by FROM documents')
        .getSingle();
    expect(row.readNullable<String>('warranty_until'), isNull);
    expect(row.readNullable<String>('return_by'), isNull);
  });
}

void migrationTo7() {
  test('6 -> 7 creates the savings goal tables', () async {
    final db = AppDatabase(
      NativeDatabase.memory(
        setup: (raw) {
          raw.execute('PRAGMA foreign_keys = ON');
          raw.execute('PRAGMA user_version = 6');
        },
      ),
    );
    addTearDown(db.close);
    await db.customStatement(
      'INSERT INTO savings_goals (id, created_at, updated_at, name, '
      "target_minor) VALUES ('g1', 1, 1, 'Holiday', 100000)",
    );
    await db.customStatement(
      'INSERT INTO savings_goal_entries (id, created_at, updated_at, '
      "goal_id, amount_minor, entry_date) VALUES ('e1', 1, 1, 'g1', 5000, "
      "'2026-12-01')",
    );
    final goal = await db
        .customSelect(
          'SELECT currency_code, start_minor, is_archived '
          'FROM savings_goals',
        )
        .getSingle();
    expect(goal.read<String>('currency_code'), 'MYR');
    expect(goal.read<int>('start_minor'), 0);
    expect(goal.read<int>('is_archived'), 0);
    // A goal needs a positive target and an entry cannot be zero.
    expect(
      () => db.customStatement(
        'INSERT INTO savings_goals (id, created_at, updated_at, name, '
        "target_minor) VALUES ('g2', 1, 1, 'Bad', 0)",
      ),
      throwsA(anything),
    );
    expect(
      () => db.customStatement(
        'INSERT INTO savings_goal_entries (id, created_at, updated_at, '
        "goal_id, amount_minor, entry_date) VALUES ('e2', 1, 1, 'g1', 0, "
        "'2026-12-01')",
      ),
      throwsA(anything),
    );
  });
}

void migrationTo8() {
  test('7 -> 8 creates the saved scenarios table', () async {
    final db = AppDatabase(
      NativeDatabase.memory(
        setup: (raw) {
          raw.execute('PRAGMA foreign_keys = ON');
          raw.execute('PRAGMA user_version = 7');
        },
      ),
    );
    addTearDown(db.close);
    await db.customStatement(
      'INSERT INTO simulator_scenarios (id, created_at, updated_at, name, '
      "levers_json) VALUES ('s1', 1, 1, 'Cut dining', '[]')",
    );
    final row = await db
        .customSelect('SELECT months FROM simulator_scenarios')
        .getSingle();
    expect(row.read<int>('months'), 12);
    expect(
      () => db.customStatement(
        'INSERT INTO simulator_scenarios (id, created_at, updated_at, name, '
        "levers_json) VALUES ('s2', 1, 1, '', '[]')",
      ),
      throwsA(anything),
    );
  });
}
