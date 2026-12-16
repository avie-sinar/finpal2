import 'package:drift/drift.dart';

/// One step upgrades the database from version `n` to `n + 1`.
typedef MigrationStep = Future<void> Function(Migrator m);

/// Registered migration steps, keyed by the version they upgrade FROM.
///
/// Version 1 is the first release, so the map is empty. Every schema change
/// adds an entry here, bumps `AppDatabase.schemaVersion`, and gets a test that
/// opens a database created at the previous version.
final Map<int, MigrationStep> migrationSteps = <int, MigrationStep>{};

/// Runs every step from [from] up to (not including) [to], in order.
///
/// Throws [StateError] when a step is missing, so an upgrade can never
/// silently skip a change and leave data in an unknown shape.
Future<void> runMigrations(Migrator m, int from, int to) async {
  for (var version = from; version < to; version++) {
    final step = migrationSteps[version];
    if (step == null) {
      throw StateError('No migration registered from schema $version');
    }
    await step(m);
  }
}
