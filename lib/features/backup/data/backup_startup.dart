import 'dart:io';

import 'package:finance_planner/features/backup/data/restore_swap.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Where the live data is. The database file is where `driftDatabase` puts
/// it (`database_provider.dart`); the file store is `fileStoreProvider`'s.
/// The restore work folder is on the same storage so that moving data into
/// place is a rename.
Future<BackupPaths> resolveBackupPaths() async {
  final base = await getApplicationDocumentsDirectory();
  return BackupPaths(
    database: File(p.join(base.path, 'finance_planner.sqlite')),
    filesRoot: Directory(p.join(base.path, 'finance_planner_files')),
    workRoot: Directory(p.join(base.path, 'finance_planner_restore')),
  );
}

/// Finishes a restore that was asked for. Called first thing in `main()`,
/// before anything opens the database. Never throws: the app must start
/// whatever happens here.
Future<void> applyPendingRestoreOnStart() async {
  try {
    await applyPendingRestore(await resolveBackupPaths());
  } on Object {
    // The outcome is recorded by the restore itself; nothing more to do.
  }
}
