import 'dart:io';

import 'package:finance_planner/core/errors/result.dart';
import 'package:finance_planner/core/logging/app_logger.dart';
import 'package:finance_planner/features/backup/data/backup_service.dart';
import 'package:finance_planner/features/backup/data/drive_access.dart';
import 'package:finance_planner/features/backup/data/restore_swap.dart';
import 'package:finance_planner/features/backup/domain/backup_models.dart';
import 'package:finance_planner/features/backup/domain/drive_models.dart';
import 'package:path/path.dart' as p;

const AppLogger _log = AppLogger('drive-backup');

/// How many backups are kept in Google Drive; older ones are removed after a
/// new one is uploaded.
const int driveBackupsKept = 3;

/// Backs up to, and restores from, the app's hidden Google Drive folder.
/// The file is encrypted on the phone first, so Google only ever holds the
/// locked file.
class DriveBackupService {
  DriveBackupService({
    required BackupService backups,
    required DriveAccess access,
    required Future<BackupPaths> Function() paths,
    int keep = driveBackupsKept,
  })  : _backups = backups,
        _access = access,
        _paths = paths,
        _keep = keep;

  final BackupService _backups;
  final DriveAccess _access;
  final Future<BackupPaths> Function() _paths;
  final int _keep;

  Failure _failure(Object e, String what) {
    if (e is DriveException) return StorageFailure(e.message);
    _log.error(what, e);
    return const StorageFailure('Google Drive could not be reached.');
  }

  /// Makes a backup and uploads it. Returns the stored file.
  Future<Result<DriveBackupFile>> backUp(String password) async {
    final made = await _backups.createBackup(password);
    if (made case Err(:final failure)) return Result.err(failure);
    final backup = (made as Ok<CreatedBackup>).value;
    DriveBackupClient? client;
    try {
      client = await _access.client();
      final stored = await client.upload(
        File(backup.path),
        name: p.basename(backup.path),
      );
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

  /// Downloads [file], opens it with [password] and prepares it for a
  /// restore. Nothing on the phone changes until `scheduleRestore`.
  Future<Result<BackupSummary>> prepareRestore(
    DriveBackupFile file,
    String password,
  ) async {
    DriveBackupClient? client;
    File? downloaded;
    try {
      final paths = await _paths();
      final dir = Directory(p.join(paths.workRoot.path, 'download'));
      if (await dir.exists()) await dir.delete(recursive: true);
      await dir.create(recursive: true);
      downloaded = File(p.join(dir.path, 'drive.fpbk'));
      client = await _access.client();
      await client.download(file.id, downloaded);
      client.close();
      client = null;
      return await _backups.prepareRestore(downloaded, password);
    } on Object catch (e) {
      return Result.err(_failure(e, 'download'));
    } finally {
      client?.close();
      try {
        if (downloaded != null && await downloaded.parent.exists()) {
          await downloaded.parent.delete(recursive: true);
        }
      } on Object {
        // Left for the next restore to clear.
      }
    }
  }
}
