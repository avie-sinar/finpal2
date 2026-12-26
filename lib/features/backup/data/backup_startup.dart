import 'dart:convert';
import 'dart:io';

import 'package:finance_planner/core/theme/appearance_controller.dart';
import 'package:finance_planner/features/backup/data/restore_swap.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

/// The settings kept outside the database that a backup carries and a
/// restore brings back.
const Set<String> restorablePreferenceKeys = {appearancePrefsKey};

/// Finishes a restore that was asked for. Called first thing in `main()`,
/// before anything opens the database. Never throws: the app must start
/// whatever happens here.
Future<void> applyPendingRestoreOnStart() async {
  try {
    final paths = await resolveBackupPaths();
    // Read now: the swap removes the staged folder.
    final settings = await _readSettings(paths);
    final outcome = await applyPendingRestore(paths);
    if (outcome?.status == RestoreStatus.applied && settings != null) {
      await _applySettings(settings);
    }
  } on Object {
    // The outcome is recorded by the restore itself; nothing more to do.
  }
}

Future<Map<String, String>?> _readSettings(BackupPaths paths) async {
  try {
    if (!await paths.marker.exists()) return null;
    final file = File(p.join(paths.staged.path, 'preferences.json'));
    if (!await file.exists()) return null;
    final json = jsonDecode(await file.readAsString());
    if (json is! Map<String, Object?>) return null;
    return {
      for (final e in json.entries)
        if (restorablePreferenceKeys.contains(e.key) && e.value is String)
          e.key: e.value! as String,
    };
  } on Object {
    return null;
  }
}

Future<void> _applySettings(Map<String, String> settings) async {
  try {
    final prefs = await SharedPreferences.getInstance();
    for (final e in settings.entries) {
      await prefs.setString(e.key, e.value);
    }
  } on Object {
    // The theme is a convenience; the data is already restored.
  }
}
