import 'dart:io';

import 'package:finance_planner/core/errors/result.dart';
import 'package:finance_planner/core/logging/app_logger.dart';
import 'package:finance_planner/features/backup/data/backup_engine.dart';
import 'package:finance_planner/features/backup/data/backup_format.dart';
import 'package:finance_planner/features/backup/data/backup_service.dart';
import 'package:finance_planner/features/backup/data/drive_access.dart';
import 'package:finance_planner/features/backup/data/restore_swap.dart';
import 'package:finance_planner/features/backup/domain/backup_errors.dart';
import 'package:finance_planner/features/backup/domain/backup_models.dart';
import 'package:finance_planner/features/backup/domain/drive_models.dart';
import 'package:path/path.dart' as p;

const AppLogger _log = AppLogger('drive-backup');

/// How many backups are kept in Google Drive; older ones are removed after a
/// new one is uploaded.
const int driveBackupsKept = 3;

/// A backup fetched from Drive, waiting to be checked.
class DownloadedBackup {
  const DownloadedBackup({required this.file, required this.needsPassword});

  final File file;

  /// Only for backups made before Drive backups stopped using a password.
  final bool needsPassword;
}

/// Backs up to, and restores from, the app's hidden Google Drive folder.
/// Drive backups are not password-locked: they are protected by the Google
/// account and by living in a folder only this app can see.
class DriveBackupService {
  DriveBackupService({
    required BackupService backups,
    required DriveAccess access,
    required Future<BackupPaths> Function() paths,
    int keep = driveBackupsKept,
  }) : _backups = backups,
       _access = access,
       _paths = paths,
       _keep = keep;

  final BackupService _backups;
  final DriveAccess _access;
  final Future<BackupPaths> Function() _paths;
  final int _keep;

  Failure _failure(Object e, String what) {
    if (e is DriveException) return DriveFailure(e.message, e.kind);
    if (e is BackupException) return ValidationFailure(e.message);
    _log.error(what, e);
    return const DriveFailure(
      'Google Drive could not be reached.',
      DriveErrorKind.other,
    );
  }

  /// Makes a backup and uploads it. The new file counts as stored only after
  /// Drive reports the size that was sent. The local copy is deleted either
  /// way: it is not locked, so it must not be left lying around.
  Future<Result<DriveBackupFile>> backUp() async {
    final made = await _backups.createBackup(null, record: false);
    if (made case Err(:final failure)) {
      await _backups.recordHistory(
        location: 'google_drive',
        status: 'failed',
        sizeBytes: 0,
      );
      return Result.err(failure);
    }
    final backup = (made as Ok<CreatedBackup>).value;
    DriveBackupClient? client;
    try {
      client = await _access.client();
      final stored = await client.upload(
        File(backup.path),
        name: p.basename(backup.path),
        properties: {
          'appVersion': ?backup.appVersion,
          'schema': '${backup.schemaVersion}',
          'format': '$backupFormatVersion',
          'locked': 'false',
          'files': '${backup.fileCount}',
        },
      );
      if (stored.sizeBytes != backup.sizeBytes) {
        try {
          await client.delete(stored.id);
        } on Object catch (e) {
          _log.error('verify-cleanup', e);
        }
        throw const DriveException(
          'The upload could not be verified, so it was discarded. Try again.',
        );
      }
      await _backups.recordHistory(
        location: 'google_drive',
        status: 'ok',
        sizeBytes: stored.sizeBytes,
      );
      await _prune(client);
      return Result.ok(stored);
    } on Object catch (e) {
      await _backups.recordHistory(
        location: 'google_drive',
        status: 'failed',
        sizeBytes: backup.sizeBytes,
      );
      return Result.err(_failure(e, 'upload'));
    } finally {
      client?.close();
      await _backups.discardOutput();
    }
  }

  /// Removes backups beyond the newest [_keep]. A failure here is not
  /// reported: the new backup is already safe.
  Future<void> _prune(DriveBackupClient client) async {
    try {
      final all = await client.list();
      for (final old in all.skip(_keep)) {
        await client.delete(old.id);
      }
    } on Object catch (e) {
      _log.error('prune', e);
    }
  }

  /// The backups in Drive, newest first.
  Future<Result<List<DriveBackupFile>>> list() async {
    DriveBackupClient? client;
    try {
      client = await _access.client();
      return Result.ok(await client.list());
    } on Object catch (e) {
      return Result.err(_failure(e, 'list'));
    } finally {
      client?.close();
    }
  }

  /// Fetches [file] from Drive. Nothing is restored.
  Future<Result<DownloadedBackup>> download(DriveBackupFile file) async {
    DriveBackupClient? client;
    try {
      final paths = await _paths();
      final dir = Directory(p.join(paths.workRoot.path, 'download'));
      if (await dir.exists()) await dir.delete(recursive: true);
      await dir.create(recursive: true);
      final target = File(p.join(dir.path, 'drive.fpbk'));
      client = await _access.client();
      await client.download(file.id, target);
      return Result.ok(
        DownloadedBackup(
          file: target,
          needsPassword: await backupNeedsPassword(target),
        ),
      );
    } on Object catch (e) {
      await discardDownload();
      return Result.err(_failure(e, 'download'));
    } finally {
      client?.close();
    }
  }

  /// Opens and checks a downloaded backup and prepares it for a restore.
  /// Nothing on the phone changes until the restore is applied.
  Future<Result<BackupSummary>> prepare(
    DownloadedBackup download, {
    String? password,
  }) => _backups.prepareRestore(download.file, password);

  /// Deletes the downloaded copy.
  Future<void> discardDownload() async {
    try {
      final dir = Directory(p.join((await _paths()).workRoot.path, 'download'));
      if (await dir.exists()) await dir.delete(recursive: true);
    } on Object {
      // Cleared by the next download.
    }
  }
}
