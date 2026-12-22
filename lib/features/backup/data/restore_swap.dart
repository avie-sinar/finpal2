import 'dart:convert';
import 'dart:io';

import 'package:finance_planner/features/backup/data/backup_engine.dart';
import 'package:finance_planner/features/backup/data/backup_manifest.dart';
import 'package:path/path.dart' as p;

/// Where the live data is and where restores are prepared.
///
/// Inside [workRoot]:
/// * `staged/`   a restored backup, checked and waiting for the next start
/// * `previous/` the live data while a swap is under way
/// * `safety/`   the data that was live before the last restore (for undo)
/// * `pending.json` and `last_restore.json`  the swap's progress and outcome
///
/// [workRoot] must be on the same storage as the live data so that moving
/// folders is a rename.
class BackupPaths {
  BackupPaths({
    required this.database,
    required this.filesRoot,
    required this.workRoot,
  });

  /// The live SQLite file.
  final File database;

  /// The live receipt file store folder.
  final Directory filesRoot;
  final Directory workRoot;

  Directory get staged => Directory(p.join(workRoot.path, 'staged'));
  Directory get previous => Directory(p.join(workRoot.path, 'previous'));
  Directory get safety => Directory(p.join(workRoot.path, 'safety'));
  File get marker => File(p.join(workRoot.path, 'pending.json'));
  File get outcomeFile => File(p.join(workRoot.path, 'last_restore.json'));

  Directory directoryFor(RestoreSource source) =>
      source == RestoreSource.staged ? staged : safety;
}

enum RestoreSource { staged, safety }

enum RestoreStatus {
  /// The restored data is now live.
  applied,

  /// Something failed part-way and the previous data was put back.
  rolledBack,

  /// Nothing was changed (the prepared data was missing or unusable).
  failed,
}

class RestoreOutcome {
  const RestoreOutcome(this.status, this.atUtcMillis);

  final RestoreStatus status;
  final int atUtcMillis;
}

const String _dbName = 'database.sqlite';
const String _storeName = 'store';
const List<String> _dbSuffixes = ['', '-wal', '-shm', '-journal'];

/// Extracts [backup], checks it, and leaves it in `staged/`, ready for
/// [markRestorePending]. Nothing live is touched. Throws a
/// `BackupException` (nothing is left staged) if the password is wrong or the
/// file is not a sound backup of this app.
Future<BackupManifest> stageBackup({
  required File backup,
  required String password,
  required BackupPaths paths,
}) async {
  final staged = paths.staged;
  if (await staged.exists()) await staged.delete(recursive: true);
  try {
    final manifest = await extractBackup(backup, password, staged);
    await validateBackupDatabase(File(p.join(staged.path, _dbName)));
    return manifest;
  } on Object {
    if (await staged.exists()) await staged.delete(recursive: true);
    rethrow;
  }
}

/// Asks for [source] to replace the live data the next time the app starts.
Future<void> markRestorePending(BackupPaths paths, RestoreSource source) async {
  await paths.workRoot.create(recursive: true);
  await paths.marker.writeAsString(
    jsonEncode({'source': source.name, 'phase': 'pending'}),
    flush: true,
  );
}

Future<bool> hasPendingRestore(BackupPaths paths) => paths.marker.exists();

/// True when the data from before the last restore is still kept.
Future<bool> hasSafetyCopy(BackupPaths paths) async =>
    File(p.join(paths.safety.path, _dbName)).exists();

/// Drops a prepared restore that was never applied.
Future<void> cancelPendingRestore(BackupPaths paths) async {
  if (await paths.marker.exists()) await paths.marker.delete();
  if (await paths.staged.exists()) await paths.staged.delete(recursive: true);
}

/// The result of the last restore the app attempted, if any.
Future<RestoreOutcome?> lastRestoreOutcome(BackupPaths paths) async {
  try {
    final json = jsonDecode(await paths.outcomeFile.readAsString());
    if (json is! Map<String, Object?>) return null;
    final status =
        RestoreStatus.values.firstWhere((s) => s.name == json['status']);
    final at = json['at'];
    return at is int ? RestoreOutcome(status, at) : null;
  } on Object {
    return null;
  }
}

/// Runs a restore that was asked for, or finishes or undoes one that was
/// interrupted. **Call before the database is opened** (at the top of
/// `main`). Never throws: problems end as [RestoreStatus.failed] or
/// [RestoreStatus.rolledBack], with the earlier data in place.
///
/// [onStep] is for tests: it is called before each step and may throw.
Future<RestoreOutcome?> applyPendingRestore(
  BackupPaths paths, {
  DateTime Function()? now,
  Future<void> Function(String step)? onStep,
}) async {
  if (!await paths.marker.exists()) return null;
  final clock = now ?? DateTime.now;

  Future<RestoreOutcome> finish(RestoreStatus status) async {
    final outcome =
        RestoreOutcome(status, clock().toUtc().millisecondsSinceEpoch);
    try {
      await paths.outcomeFile.writeAsString(
        jsonEncode({'status': status.name, 'at': outcome.atUtcMillis}),
        flush: true,
      );
      if (await paths.marker.exists()) await paths.marker.delete();
    } on Object {
      // The data is already settled; only the note about it is lost.
    }
    return outcome;
  }

  final Map<String, Object?> marker;
  final RestoreSource source;
  final String phase;
  try {
    final json = jsonDecode(await paths.marker.readAsString());
    marker = json as Map<String, Object?>;
    source = RestoreSource.values.firstWhere((s) => s.name == marker['source']);
    phase = marker['phase'] as String;
  } on Object {
    return finish(RestoreStatus.failed);
  }
  final sourceDir = paths.directoryFor(source);

  try {
    if (phase == 'installed') {
      // Everything was swapped; only the tidying was interrupted.
      await _tidy(paths, sourceDir);
      return await finish(RestoreStatus.applied);
    }
    if (phase == 'swapping') {
      // Interrupted part-way: put the earlier data back.
      await _rollback(paths, sourceDir);
      return await finish(RestoreStatus.rolledBack);
    }
    if (!await File(p.join(sourceDir.path, _dbName)).exists()) {
      return await finish(RestoreStatus.failed);
    }
  } on Object {
    return finish(RestoreStatus.failed);
  }

  try {
    await _writeMarker(paths, source, 'swapping');
    if (await paths.previous.exists()) {
      await paths.previous.delete(recursive: true);
    }
    await paths.previous.create(recursive: true);

    await onStep?.call('move-current');
    for (final suffix in _dbSuffixes) {
      final live = File('${paths.database.path}$suffix');
      if (await live.exists()) {
        await _move(live, p.join(paths.previous.path, '$_dbName$suffix'));
      }
    }
    if (await paths.filesRoot.exists()) {
      await _move(paths.filesRoot, p.join(paths.previous.path, _storeName));
    }

    await onStep?.call('install');
    await paths.database.parent.create(recursive: true);
    await _move(
      File(p.join(sourceDir.path, _dbName)),
      paths.database.path,
    );
    final store = Directory(p.join(sourceDir.path, _storeName));
    if (await store.exists()) await _move(store, paths.filesRoot.path);

    await onStep?.call('installed');
    await _writeMarker(paths, source, 'installed');
    await _tidy(paths, sourceDir);
    return await finish(RestoreStatus.applied);
  } on Object {
    try {
      await _rollback(paths, sourceDir);
      return await finish(RestoreStatus.rolledBack);
    } on Object {
      return await finish(RestoreStatus.failed);
    }
  }
}

Future<void> _writeMarker(
        BackupPaths paths, RestoreSource source, String phase) =>
    paths.marker.writeAsString(
      jsonEncode({'source': source.name, 'phase': phase}),
      flush: true,
    );

/// After a successful swap: the data that was live becomes the safety copy
/// (replacing the older one) and the used source folder goes away.
Future<void> _tidy(BackupPaths paths, Directory sourceDir) async {
  if (await sourceDir.exists()) await sourceDir.delete(recursive: true);
  if (await paths.previous.exists()) {
    if (await paths.safety.exists()) await paths.safety.delete(recursive: true);
    await paths.previous.rename(paths.safety.path);
  }
}

/// Puts the earlier data back. Anything already moved out of [sourceDir] and
/// into the live place goes back to [sourceDir] first, so the prepared
/// restore is not lost.
Future<void> _rollback(BackupPaths paths, Directory sourceDir) async {
  // Only items that were put aside can have been replaced; anything else
  // that is live is still the original and is left alone.
  for (final suffix in _dbSuffixes) {
    final live = File('${paths.database.path}$suffix');
    final held = File(p.join(paths.previous.path, '$_dbName$suffix'));
    if (!await held.exists()) continue;
    if (await live.exists()) {
      final home = p.join(sourceDir.path, '$_dbName$suffix');
      if (suffix == '' &&
          !await File(home).exists() &&
          await sourceDir.exists()) {
        await _move(live, home);
      } else {
        await live.delete();
      }
    }
    await _move(held, live.path);
  }
  final held = Directory(p.join(paths.previous.path, _storeName));
  if (await held.exists()) {
    if (await paths.filesRoot.exists()) {
      final home = p.join(sourceDir.path, _storeName);
      if (await sourceDir.exists() && !await Directory(home).exists()) {
        await _move(paths.filesRoot, home);
      } else {
        await paths.filesRoot.delete(recursive: true);
      }
    }
    await _move(held, paths.filesRoot.path);
  }
  if (await paths.previous.exists()) {
    await paths.previous.delete(recursive: true);
  }
}

/// Renames [from] to [to]; copies and deletes if they are on different
/// storage.
Future<void> _move(FileSystemEntity from, String to) async {
  await Directory(p.dirname(to)).create(recursive: true);
  try {
    await from.rename(to);
  } on FileSystemException {
    if (from is File) {
      await from.copy(to);
      await from.delete();
    } else if (from is Directory) {
      await _copyDirectory(from, Directory(to));
      await from.delete(recursive: true);
    } else {
      rethrow;
    }
  }
}

Future<void> _copyDirectory(Directory from, Directory to) async {
  await to.create(recursive: true);
  await for (final entity in from.list(followLinks: false)) {
    final target = p.join(to.path, p.basename(entity.path));
    if (entity is File) {
      await entity.copy(target);
    } else if (entity is Directory) {
      await _copyDirectory(entity, Directory(target));
    }
  }
}
