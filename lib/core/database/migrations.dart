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
