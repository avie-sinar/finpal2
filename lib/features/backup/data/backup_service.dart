import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:drift/drift.dart' show OrderingTerm;
import 'package:finance_planner/core/database/app_database.dart';
import 'package:finance_planner/core/errors/result.dart';
import 'package:finance_planner/core/logging/app_logger.dart';
import 'package:finance_planner/features/backup/data/backup_engine.dart';
import 'package:finance_planner/features/backup/data/backup_format.dart';
import 'package:finance_planner/features/backup/data/restore_swap.dart';
import 'package:finance_planner/features/backup/domain/backup_errors.dart';
import 'package:finance_planner/features/backup/domain/backup_models.dart';
import 'package:path/path.dart' as p;

/// Runs slow work away from the screen. Tests run it in place.
typedef BackgroundRunner =
    Future<R> Function<R>(FutureOr<R> Function() computation);

Future<R> _inIsolate<R>(FutureOr<R> Function() computation) =>
    Isolate.run(computation);

const AppLogger _log = AppLogger('backup');

// These are top-level so the closures sent to the background isolate hold
// nothing but the job itself (never the service or the database).
Future<BackupResult> _backUpAndCheck(BackupJob job) async {
  final result = await runBackup(job);
  await verifyBackup(job.output, job.password);
  return result;
}

Future<BackupResult> _runBackupJob(BackgroundRunner run, BackupJob job) =>
    run(() => _backUpAndCheck(job));

Future<BackupSummary> _runStage(
  BackgroundRunner run,
  File backup,
  String? password,
  BackupPaths paths,
) => run(() async {
  final manifest = await stageBackup(
    backup: backup,
    password: password,
    paths: paths,
  );
  return BackupSummary(
    createdAtUtcMillis: manifest.createdAtUtcMillis,
    fileCount: manifest.fileCount,
    schemaVersion: manifest.schemaVersion,
    appVersion: manifest.appVersion,
  );
});

/// Makes backups and prepares restores. Screens use this and never touch the
/// engine directly.
class BackupService {
  BackupService({
    required AppDatabase database,
    required Future<BackupPaths> Function() paths,
    BackgroundRunner runner = _inIsolate,
    int kdfIterations = defaultKdfIterations,
    int chunkSize = defaultChunkSize,
    DateTime Function()? now,
    Future<Uint8List?> Function()? preferences,
    Future<String?> Function()? appVersion,
  }) : _db = database,
       _paths = paths,
       _runner = runner,
       _kdfIterations = kdfIterations,
       _chunkSize = chunkSize,
       _now = now ?? DateTime.now,
       _preferences = preferences,
       _appVersion = appVersion;

  final AppDatabase _db;
  final Future<BackupPaths> Function() _paths;
  final BackgroundRunner _runner;
  final int _kdfIterations;
  final int _chunkSize;
  final DateTime Function() _now;
  final Future<Uint8List?> Function()? _preferences;
  final Future<String?> Function()? _appVersion;

  /// Writes a verified, encrypted backup file and returns where it is.
  ///
  /// The file stays until the next backup replaces it, because the share
  /// sheet may still be reading it after it has returned.
  ///
  /// With a [password] the file is locked (for backups that leave the phone
  /// through the share sheet); with `null` it is not (for the app's hidden
  /// Google Drive folder). With [record] false nothing is written to the
  /// backup history: the caller records the result once the file has reached
  /// where it was going.
  Future<Result<CreatedBackup>> createBackup(
    String? password, {
    bool record = true,
  }) async {
    final when = _now().toUtc();
    int size = 0;
    try {
      final paths = await _paths();
      final outDir = Directory(p.join(paths.workRoot.path, 'out'));
      if (await outDir.exists()) await outDir.delete(recursive: true);
      await outDir.create(recursive: true);
      final tmpDir = Directory(p.join(paths.workRoot.path, 'tmp'));
      if (await tmpDir.exists()) await tmpDir.delete(recursive: true);
      await tmpDir.create(recursive: true);
      final snapshot = File(p.join(tmpDir.path, 'snapshot.sqlite'));
      try {
        final version = await _appVersion?.call();
        await snapshotDatabase(_db, snapshot);
        final output = File(p.join(outDir.path, _fileName(when.toLocal())));
        final result = await _runBackupJob(
          _runner,
          BackupJob(
            databaseSnapshot: snapshot,
            filesRoot: paths.filesRoot,
            output: output,
            password: password,
            schemaVersion: AppDatabase.currentSchemaVersion,
            createdAtUtcMillis: when.millisecondsSinceEpoch,
            kdfIterations: _kdfIterations,
            chunkSize: _chunkSize,
            appVersion: version,
            preferencesJson: await _preferences?.call(),
          ),
        );
        size = result.sizeBytes;
        if (record) await _record('ok', size);
        return Result.ok(
          CreatedBackup(
            path: output.path,
            sizeBytes: size,
            fileCount: result.fileCount,
            createdAtUtcMillis: when.millisecondsSinceEpoch,
            schemaVersion: AppDatabase.currentSchemaVersion,
            appVersion: version,
          ),
        );
      } finally {
        if (await tmpDir.exists()) await tmpDir.delete(recursive: true);
      }
    } on BackupException catch (e) {
      if (record) await _record('failed', size);
      return Result.err(ValidationFailure(e.message));
    } on Object catch (e) {
      _log.error('create', e);
      if (record) await _record('failed', size);
      return const Result.err(
        StorageFailure(
          'The backup could not be made. Check that the phone has enough '
          'free space and try again.',
        ),
      );
    }
  }

  /// Opens [file] with [password], checks it and prepares it for a restore.
  /// Nothing on the phone changes until [scheduleRestore].
  Future<Result<BackupSummary>> prepareRestore(
    File file,
    String? password,
  ) async {
    try {
      final paths = await _paths();
      await cancelPendingRestore(paths);
      final summary = await _runStage(_runner, file, password, paths);
      return Result.ok(summary);
    } on BackupException catch (e) {
      return Result.err(ValidationFailure(e.message));
    } on Object catch (e) {
      _log.error('prepare', e);
      return const Result.err(
        StorageFailure(
          'The backup could not be read. Check that the phone has enough '
          'free space and try again.',
        ),
      );
    }
  }

  /// Makes the prepared restore happen the next time the app starts.
  Future<void> scheduleRestore() async =>
      markRestorePending(await _paths(), RestoreSource.staged);

  /// Drops a prepared or scheduled restore.
  Future<void> cancelRestore() async => cancelPendingRestore(await _paths());

  /// Brings back the data that was on the phone before the last restore, the
  /// next time the app starts.
  Future<Result<void>> scheduleUndo() async {
    try {
      final paths = await _paths();
      if (!await hasSafetyCopy(paths)) {
        return const Result.err(
          NotFoundFailure('There is no earlier data to go back to.'),
        );
      }
      await cancelPendingRestore(paths);
      await markRestorePending(paths, RestoreSource.safety);
      return const Result.ok(null);
    } on Object catch (e) {
      _log.error('undo', e);
      return const Result.err(
        StorageFailure('Going back could not be prepared.'),
      );
    }
  }

  Future<BackupStatus> status() async {
    final paths = await _paths();
    return BackupStatus(
      lastBackup: await _latest('local'),
      lastDriveBackup: await _latest('google_drive'),
      restorePending: await hasPendingRestore(paths),
      hasSafetyCopy: await hasSafetyCopy(paths),
      lastRestore: await lastRestoreOutcome(paths),
    );
  }

  Future<LastBackupInfo?> _latest(String location) async {
    final rows =
        await (_db.select(_db.backupHistory)
              ..where((t) => t.status.equals('ok'))
              ..where((t) => t.location.equals(location))
              ..orderBy([(t) => OrderingTerm.desc(t.createdAt)])
              ..limit(1))
            .get();
    if (rows.isEmpty) return null;
    return LastBackupInfo(
      atUtcMillis: rows.single.createdAt,
      sizeBytes: rows.single.sizeBytes,
    );
  }

  /// Removes the backup file made by [createBackup], once it has been sent
  /// where it was going.
  Future<void> discardOutput() async {
    try {
      final dir = Directory(p.join((await _paths()).workRoot.path, 'out'));
      if (await dir.exists()) await dir.delete(recursive: true);
    } on Object catch (e) {
      _log.error('discard', e);
    }
  }

  /// The most recent attempts at [location] (`local` or `google_drive`),
  /// newest first.
  Future<List<HistoryEntry>> history(String location, {int limit = 20}) async {
    final rows =
        await (_db.select(_db.backupHistory)
              ..where((t) => t.location.equals(location))
              ..orderBy([(t) => OrderingTerm.desc(t.createdAt)])
              ..limit(limit))
            .get();
    return [
      for (final r in rows)
        HistoryEntry(
          atUtcMillis: r.createdAt,
          sizeBytes: r.sizeBytes,
          ok: r.status == 'ok',
        ),
    ];
  }

  /// Notes one attempt in the backup history (`local` or `google_drive`,
  /// `ok` or `failed`). Never throws.
  Future<void> recordHistory({
    required String location,
    required String status,
    required int sizeBytes,
  }) async {
    try {
      await _db
          .into(_db.backupHistory)
          .insert(
            BackupHistoryCompanion.insert(
              location: location,
              sizeBytes: sizeBytes,
              schemaVersion: AppDatabase.currentSchemaVersion,
              status: status,
            ),
          );
    } on Object catch (e) {
      _log.error('history', e);
    }
  }

  Future<void> _record(String status, int size) =>
      recordHistory(location: 'local', status: status, sizeBytes: size);
}

String _two(int n) => n.toString().padLeft(2, '0');

/// `Finance Planner backup 2026-12-22 1630.fpbk`
String _fileName(DateTime local) =>
    'Finance Planner backup ${local.year}-${_two(local.month)}-${_two(local.day)} '
    '${_two(local.hour)}${_two(local.minute)}.fpbk';
