import 'package:drift/drift.dart';

/// One step upgrades the database from version `n` to `n + 1`.
///
/// Steps use raw SQL through [db] on purpose: generated table classes always
/// describe the CURRENT schema, so a step that used them would change meaning
/// whenever a later version changes the same table.
typedef MigrationStep = Future<void> Function(Migrator m, GeneratedDatabase db);

/// Registered migration steps, keyed by the version they upgrade FROM.
///
/// Every schema change adds an entry here, bumps
/// `AppDatabase.currentSchemaVersion`, and gets a test that opens a database
/// created at the previous version (see `migration_test.dart`).
final Map<int, MigrationStep> migrationSteps = <int, MigrationStep>{
  // 1 -> 2: a document page can keep its untouched original next to an
  // edited (cropped or rotated) working copy.
  1: (m, db) => db.customStatement(
    'ALTER TABLE document_pages ADD COLUMN original_file_id TEXT NULL '
    'REFERENCES app_files (id) ON DELETE RESTRICT',
  ),
  // 2 -> 3: recurring income (expected receipts on a schedule).
  2: (m, db) async {
    await db.customStatement(
      'CREATE TABLE recurring_incomes ('
      'id TEXT NOT NULL, '
      'created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL, '
      'deleted_at INTEGER NULL, rev INTEGER NOT NULL DEFAULT 1, '
      'name TEXT NOT NULL CHECK (LENGTH(name) BETWEEN 1 AND 120), '
      'category_id TEXT NULL, note TEXT NULL, '
      'expected_amount_minor INTEGER NOT NULL '
      'CHECK (expected_amount_minor >= 0), '
      "currency_code TEXT NOT NULL DEFAULT 'MYR', "
      'frequency TEXT NOT NULL, recurrence_rule_id TEXT NULL, '
      'start_date TEXT NOT NULL, end_date TEXT NULL, account_id TEXT NULL, '
      'is_salary INTEGER NOT NULL DEFAULT 0 CHECK (is_salary IN (0, 1)), '
      'is_active INTEGER NOT NULL DEFAULT 1 CHECK (is_active IN (0, 1)), '
      'PRIMARY KEY (id), '
      'FOREIGN KEY (category_id) REFERENCES categories (id) '
      'ON DELETE RESTRICT, '
      'FOREIGN KEY (recurrence_rule_id) REFERENCES recurrence_rules (id) '
      'ON DELETE RESTRICT, '
      'FOREIGN KEY (account_id) REFERENCES accounts (id) ON DELETE RESTRICT)',
    );
    await db.customStatement(
      'CREATE TABLE income_schedules ('
      'id TEXT NOT NULL, '
      'created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL, '
      'deleted_at INTEGER NULL, rev INTEGER NOT NULL DEFAULT 1, '
      'income_id TEXT NOT NULL, due_date TEXT NOT NULL, '
      'expected_amount_minor INTEGER NOT NULL '
      'CHECK (expected_amount_minor >= 0), '
      'skipped INTEGER NOT NULL DEFAULT 0 CHECK (skipped IN (0, 1)), '
      'received_on TEXT NULL, received_amount_minor INTEGER NULL, '
      'transaction_id TEXT NULL, '
      'PRIMARY KEY (id), '
      'FOREIGN KEY (income_id) REFERENCES recurring_incomes (id) '
      'ON DELETE CASCADE, '
      'FOREIGN KEY (transaction_id) REFERENCES transactions (id) '
      'ON DELETE RESTRICT)',
    );
    await db.customStatement(
      'CREATE UNIQUE INDEX uq_income_schedules_due '
      'ON income_schedules (income_id, due_date) WHERE deleted_at IS NULL',
    );
    await db.customStatement(
      'CREATE UNIQUE INDEX uq_income_schedules_transaction '
      'ON income_schedules (transaction_id) '
      'WHERE transaction_id IS NOT NULL AND deleted_at IS NULL',
    );
    await db.customStatement(
      'CREATE INDEX idx_income_schedules_due ON income_schedules (due_date)',
    );
  },
  // 3 -> 4: documents can be flagged (tax, warranty, favourite, ...).
  3: (m, db) => db.customStatement(
    'ALTER TABLE documents ADD COLUMN flags INTEGER NOT NULL DEFAULT 0 '
    'CHECK (flags >= 0)',
  ),
  // 4 -> 5: labels the user makes themselves, and which documents have them.
  4: (m, db) async {
    await db.customStatement(
      'CREATE TABLE document_labels ('
      'id TEXT NOT NULL, '
      'created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL, '
      'deleted_at INTEGER NULL, rev INTEGER NOT NULL DEFAULT 1, '
      'name TEXT NOT NULL CHECK (LENGTH(name) BETWEEN 1 AND 40), '
      'PRIMARY KEY (id))',
    );
    await db.customStatement(
      'CREATE TABLE document_label_links ('
      'id TEXT NOT NULL, '
      'created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL, '
      'deleted_at INTEGER NULL, rev INTEGER NOT NULL DEFAULT 1, '
      'document_id TEXT NOT NULL, label_id TEXT NOT NULL, '
      'PRIMARY KEY (id), '
      'FOREIGN KEY (document_id) REFERENCES documents (id) '
      'ON DELETE CASCADE, '
      'FOREIGN KEY (label_id) REFERENCES document_labels (id) '
      'ON DELETE CASCADE)',
    );
    await db.customStatement(
      'CREATE UNIQUE INDEX uq_document_labels_name '
      'ON document_labels (name COLLATE NOCASE) WHERE deleted_at IS NULL',
    );
    await db.customStatement(
      'CREATE UNIQUE INDEX uq_document_label_links_pair '
      'ON document_label_links (document_id, label_id) '
      'WHERE deleted_at IS NULL',
    );
  },
  // 5 -> 6: warranty and return-by dates on documents.
  5: (m, db) async {
    await db.customStatement(
      'ALTER TABLE documents ADD COLUMN warranty_until TEXT NULL',
    );
    await db.customStatement(
      'ALTER TABLE documents ADD COLUMN return_by TEXT NULL',
    );
  },
  // 6 -> 7: savings goals and the deposits made towards them.
  6: (m, db) async {
    await db.customStatement(
      'CREATE TABLE savings_goals ('
      'id TEXT NOT NULL, '
      'created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL, '
      'deleted_at INTEGER NULL, rev INTEGER NOT NULL DEFAULT 1, '
      'name TEXT NOT NULL CHECK (LENGTH(name) BETWEEN 1 AND 60), '
      'target_minor INTEGER NOT NULL CHECK (target_minor > 0), '
      "currency_code TEXT NOT NULL DEFAULT 'MYR', "
      'target_date TEXT NULL, '
      'start_minor INTEGER NOT NULL DEFAULT 0 CHECK (start_minor >= 0), '
      'return_pct REAL NOT NULL DEFAULT 0, '
      "icon_key TEXT NOT NULL DEFAULT 'savings', "
      'color_value INTEGER NULL, note TEXT NULL, '
      'is_archived INTEGER NOT NULL DEFAULT 0 CHECK (is_archived IN (0, 1)), '
      'PRIMARY KEY (id))',
    );
    await db.customStatement(
      'CREATE TABLE savings_goal_entries ('
      'id TEXT NOT NULL, '
      'created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL, '
      'deleted_at INTEGER NULL, rev INTEGER NOT NULL DEFAULT 1, '
      'goal_id TEXT NOT NULL, '
      'amount_minor INTEGER NOT NULL CHECK (NOT (amount_minor = 0)), '
      'entry_date TEXT NOT NULL, note TEXT NULL, '
      'PRIMARY KEY (id), '
      'FOREIGN KEY (goal_id) REFERENCES savings_goals (id) '
      'ON DELETE CASCADE)',
    );
  },
  // 7 -> 8: saved what-if scenarios.
  7: (m, db) async {
    await db.customStatement(
      'CREATE TABLE simulator_scenarios ('
      'id TEXT NOT NULL, '
      'created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL, '
      'deleted_at INTEGER NULL, rev INTEGER NOT NULL DEFAULT 1, '
      'name TEXT NOT NULL CHECK (LENGTH(name) BETWEEN 1 AND 60), '
      'months INTEGER NOT NULL DEFAULT 12, '
      'levers_json TEXT NOT NULL, '
      'PRIMARY KEY (id))',
    );
  },
};

/// Runs every step from [from] up to (not including) [to], in order.
///
/// Throws [StateError] when a step is missing, so an upgrade can never
/// silently skip a change and leave data in an unknown shape.
Future<void> runMigrations(
  Migrator m,
  GeneratedDatabase db,
  int from,
  int to,
) async {
  for (var version = from; version < to; version++) {
    final step = migrationSteps[version];
    if (step == null) {
      throw StateError('No migration registered from schema $version');
    }
    await step(m, db);
  }
}
