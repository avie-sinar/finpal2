import 'package:drift/native.dart';
import 'package:finance_planner/core/database/app_database.dart';
import 'package:finance_planner/core/database/migrations.dart';
import 'package:flutter_test/flutter_test.dart';

const _expectedTables = <String>{
  'profiles',
  'app_files',
  'accounts',
  'categories',
  'transactions',
  'transaction_items',
  'documents',
  'document_pages',
  'document_labels',
  'document_label_links',
  'transaction_documents',
  'recurrence_rules',
  'commitments',
  'commitment_schedules',
  'commitment_payments',
  'commitment_documents',
  'recurring_incomes',
  'income_schedules',
  'budgets',
  'budget_categories',
  'monthly_plans',
  'planned_expenses',
  'savings_goals',
  'simulator_scenarios',
  'savings_goal_entries',
  'notification_settings',
  'application_preferences',
  'sync_metadata',
  'change_log',
  'backup_history',
};

void main() {
  late AppDatabase db;

  setUp(() {
    db = AppDatabase(
      NativeDatabase.memory(
        setup: (raw) => raw.execute('PRAGMA foreign_keys = ON'),
      ),
    );
  });

  tearDown(() async {
    await db.close();
  });

  Future<void> insertAccount(String id) => db.customStatement(
    'INSERT INTO accounts (id, created_at, updated_at, name, account_type) '
    "VALUES (?, 0, 0, 'Cash', 'cash')",
    [id],
  );

  Future<void> insertCategory(String id) => db.customStatement(
    'INSERT INTO categories (id, created_at, updated_at, name, kind) '
    "VALUES (?, 0, 0, 'Groceries', 'expense')",
    [id],
  );

  Future<void> insertTransaction(
    String id, {
    String type = 'expense',
    int amount = 1000,
    String? categoryId,
    String? accountId,
    String? toAccountId,
  }) => db.customStatement(
    'INSERT INTO transactions (id, created_at, updated_at, title, tx_type, '
    'amount_minor, base_amount_minor, occurred_on, category_id, '
    'account_id, to_account_id) '
    "VALUES (?, 0, 0, 'Test', ?, ?, ?, '2026-12-16', ?, ?, ?)",
    [id, type, amount, amount, categoryId, accountId, toAccountId],
  );

  Future<void> insertCommitment(String id) => db.customStatement(
    'INSERT INTO commitments (id, created_at, updated_at, name, '
    'expected_amount_minor, frequency, start_date) '
    "VALUES (?, 0, 0, 'Internet', 10000, 'monthly', '2026-01-01')",
    [id],
  );

  Future<void> insertSchedule(String id, String commitmentId, String due) =>
      db.customStatement(
        'INSERT INTO commitment_schedules (id, created_at, updated_at, '
        'commitment_id, due_date, expected_amount_minor) '
        'VALUES (?, 0, 0, ?, ?, 10000)',
        [id, commitmentId, due],
      );

  Future<void> insertPayment(String id, String scheduleId, String txId) =>
      db.customStatement(
        'INSERT INTO commitment_payments (id, created_at, updated_at, '
        'schedule_id, paid_on, amount_minor, transaction_id) '
        "VALUES (?, 0, 0, ?, '2026-12-01', 10000, ?)",
        [id, scheduleId, txId],
      );

  Future<int> count(String table) async {
    final rows = await db
        .customSelect('SELECT COUNT(*) AS c FROM $table')
        .get();
    return rows.single.read<int>('c');
  }

  group('schema', () {
    test('creates exactly the planned tables', () async {
      final rows = await db
          .customSelect(
            "SELECT name FROM sqlite_master WHERE type = 'table' "
            "AND name NOT LIKE 'sqlite_%'",
          )
          .get();
      final names = rows.map((r) => r.read<String>('name')).toSet();
      expect(names, _expectedTables);
    });

    test('foreign keys are enforced', () async {
      final rows = await db.customSelect('PRAGMA foreign_keys').get();
      expect(rows.single.read<int>('foreign_keys'), 1);
    });

    test('every version below the current one has a migration step', () {
      expect(db.schemaVersion, 8);
      expect(migrationSteps.keys, [1, 2, 3, 4, 5, 6, 7]);
    });

    test('Dart inserts generate UUID v7 ids and timestamps', () async {
      await db
          .into(db.accounts)
          .insert(
            AccountsCompanion.insert(name: 'Maybank', accountType: 'bank'),
          );
      final row = await db.select(db.accounts).getSingle();
      expect(
        row.id,
        matches(
          RegExp(
            r'^[0-9a-f]{8}-[0-9a-f]{4}-7[0-9a-f]{3}-[89ab][0-9a-f]{3}-'
            r'[0-9a-f]{12}$',
          ),
        ),
      );
      expect(row.createdAt, greaterThan(0));
      expect(row.rev, 1);
      expect(row.deletedAt, isNull);
      expect(row.currencyCode, 'MYR');
    });
  });

  group('transactions', () {
    test('accepts a valid expense, income and transfer', () async {
      await insertAccount('a1');
      await insertAccount('a2');
      await insertCategory('c1');
      await insertTransaction('t1', categoryId: 'c1', accountId: 'a1');
      await insertTransaction('t2', type: 'income', accountId: 'a1');
      await insertTransaction(
        't3',
        type: 'transfer',
        accountId: 'a1',
        toAccountId: 'a2',
      );
      expect(await count('transactions'), 3);
    });

    test('rejects a negative amount', () async {
      await expectLater(
        insertTransaction('t1', amount: -1),
        throwsA(isA<Exception>()),
      );
    });

    test('rejects an unknown type', () async {
      await expectLater(
        insertTransaction('t1', type: 'refund'),
        throwsA(isA<Exception>()),
      );
    });

    test('a transfer needs a destination account', () async {
      await insertAccount('a1');
      await expectLater(
        insertTransaction('t1', type: 'transfer', accountId: 'a1'),
        throwsA(isA<Exception>()),
      );
    });

    test('an expense must not have a destination account', () async {
      await insertAccount('a1');
      await insertAccount('a2');
      await expectLater(
        insertTransaction('t1', accountId: 'a1', toAccountId: 'a2'),
        throwsA(isA<Exception>()),
      );
    });

    test('a transfer cannot have a category', () async {
      await insertAccount('a1');
      await insertAccount('a2');
      await insertCategory('c1');
      await expectLater(
        insertTransaction(
          't1',
          type: 'transfer',
          categoryId: 'c1',
          accountId: 'a1',
          toAccountId: 'a2',
        ),
        throwsA(isA<Exception>()),
      );
    });

    test('a category in use cannot be hard-deleted', () async {
      await insertCategory('c1');
      await insertTransaction('t1', categoryId: 'c1');
      await expectLater(
        db.customStatement("DELETE FROM categories WHERE id = 'c1'"),
        throwsA(isA<Exception>()),
      );
      expect(await count('categories'), 1);
    });

    test('deleting a transaction removes its items', () async {
      await insertTransaction('t1');
      await db.customStatement(
        'INSERT INTO transaction_items (id, created_at, updated_at, '
        'transaction_id, name, unit_price_minor, total_minor) '
        "VALUES ('i1', 0, 0, 't1', 'Rice', 3500, 3500)",
      );
      await db.customStatement("DELETE FROM transactions WHERE id = 't1'");
      expect(await count('transaction_items'), 0);
    });

    test('an item may have a different category from its parent', () async {
      await insertCategory('c1');
      await insertCategory('c2');
      await insertTransaction('t1', categoryId: 'c1');
      await db.customStatement(
        'INSERT INTO transaction_items (id, created_at, updated_at, '
        'transaction_id, name, unit_price_minor, total_minor, category_id) '
        "VALUES ('i1', 0, 0, 't1', 'Panadol', 2000, 2000, 'c2')",
      );
      expect(await count('transaction_items'), 1);
    });
  });

  group('commitments', () {
    test('one schedule per commitment and due date', () async {
      await insertCommitment('m1');
      await insertSchedule('s1', 'm1', '2026-12-01');
      await expectLater(
        insertSchedule('s2', 'm1', '2026-12-01'),
        throwsA(isA<Exception>()),
      );
      await insertSchedule('s3', 'm1', '2027-01-01');
      expect(await count('commitment_schedules'), 2);
    });

    test('a soft-deleted schedule does not block its replacement', () async {
      await insertCommitment('m1');
      await insertSchedule('s1', 'm1', '2026-12-01');
      await db.customStatement(
        "UPDATE commitment_schedules SET deleted_at = 1 WHERE id = 's1'",
      );
      await insertSchedule('s2', 'm1', '2026-12-01');
      expect(await count('commitment_schedules'), 2);
    });

    test('one expense transaction cannot be linked to two payments', () async {
      await insertCommitment('m1');
      await insertSchedule('s1', 'm1', '2026-12-01');
      await insertSchedule('s2', 'm1', '2027-01-01');
      await insertTransaction('t1');
      await insertPayment('p1', 's1', 't1');
      await expectLater(
        insertPayment('p2', 's2', 't1'),
        throwsA(isA<Exception>()),
      );
    });

    test(
      'several payments may share one schedule (partial payments)',
      () async {
        await insertCommitment('m1');
        await insertSchedule('s1', 'm1', '2026-12-01');
        await insertTransaction('t1');
        await insertTransaction('t2');
        await insertPayment('p1', 's1', 't1');
        await insertPayment('p2', 's1', 't2');
        expect(await count('commitment_payments'), 2);
      },
    );

    test('a payment must be positive', () async {
      await insertCommitment('m1');
      await insertSchedule('s1', 'm1', '2026-12-01');
      await insertTransaction('t1');
      await expectLater(
        db.customStatement(
          'INSERT INTO commitment_payments (id, created_at, updated_at, '
          'schedule_id, paid_on, amount_minor, transaction_id) '
          "VALUES ('p1', 0, 0, 's1', '2026-12-01', 0, 't1')",
        ),
        throwsA(isA<Exception>()),
      );
    });
  });

  group('other uniqueness', () {
    test('one live plan per month', () async {
      Future<void> insertPlan(String id) => db.customStatement(
        'INSERT INTO monthly_plans (id, created_at, updated_at, month) '
        "VALUES (?, 0, 0, '2026-12')",
        [id],
      );
      await insertPlan('p1');
      await expectLater(insertPlan('p2'), throwsA(isA<Exception>()));
    });

    test('file paths are unique', () async {
      Future<void> insertFile(String id) => db.customStatement(
        'INSERT INTO app_files (id, created_at, updated_at, relative_path, '
        "mime_type, size_bytes, sha256, role) VALUES (?, 0, 0, 'a/b.jpg', "
        "'image/jpeg', 10, 'abc', 'original')",
        [id],
      );
      await insertFile('f1');
      await expectLater(insertFile('f2'), throwsA(isA<Exception>()));
    });
  });
}
