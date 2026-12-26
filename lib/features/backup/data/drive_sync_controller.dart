import 'package:finance_planner/core/errors/result.dart';
import 'package:finance_planner/core/logging/app_logger.dart';
import 'package:finance_planner/features/account/data/account_controller.dart';
import 'package:finance_planner/features/backup/data/backup_providers.dart';
import 'package:finance_planner/features/backup/data/drive_backup_service.dart';
import 'package:finance_planner/features/backup/data/restore_applier.dart';
import 'package:finance_planner/features/backup/data/restore_swap.dart';
import 'package:finance_planner/features/backup/domain/backup_models.dart';
import 'package:finance_planner/features/backup/domain/drive_models.dart';
import 'package:finance_planner/features/backup/domain/drive_sync_state.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

const AppLogger _log = AppLogger('drive-sync');

/// Shown when a restore is ready and waits for the app to be reopened.
const String restartNeededMessage =
    'The restore is ready. Close the app and open it again to finish.';

final restoreApplierProvider = Provider<RestoreApplier>(LiveRestoreApplier.new);

/// Runs Drive backups and restores and tracks where they stand.
///
/// The backup state and the restore state are kept apart from the account's
/// connection state. Nothing here runs by itself: a backup or restore only
/// happens when a screen asks for it after the user chose it, and signing in
/// never starts either.
class DriveSyncController extends Notifier<DriveSyncState> {
  DownloadedBackup? _download;

  DriveBackupService get _drive => ref.read(driveBackupServiceProvider);

  @override
  DriveSyncState build() => const DriveSyncState();

  /// Reads the stored history. A failed attempt never replaces the last
  /// success.
  Future<void> refresh() async {
    if (state.busy) return;
    await _read();
  }

  Future<void> _read() async {
    try {
      final service = ref.read(backupServiceProvider);
      final status = await service.status();
      final history = await service.history('google_drive');
      final last = status.lastDriveBackup;
      final DriveBackupStatus backup;
      if (history.isEmpty) {
        backup = DriveBackupStatus.neverBackedUp;
      } else if (history.first.ok) {
        backup = DriveBackupStatus.successful;
      } else {
        backup = DriveBackupStatus.failed;
      }
      state = DriveSyncState(
        backup: backup,
        restore: state.restore,
        lastSuccess: last,
        backupMessage: backup == DriveBackupStatus.failed
            ? 'The last backup did not finish.'
            : null,
        restoreMessage: state.restoreMessage,
        history: history,
        loaded: true,
        canUndo: status.hasSafetyCopy,
      );
    } on Object catch (e) {
      _log.error('refresh', e);
      state = state.copyWith(loaded: true);
    }
  }

  /// Tells the account state when Google says the sign-in or the permission
  /// is not good any more. Returns true if the user has to act.
  bool _needsAttention(Failure failure) {
    if (failure is! DriveFailure) return false;
    switch (failure.kind) {
      case DriveErrorKind.authExpired:
        ref.read(accountProvider.notifier).markExpired();
        return true;
      case DriveErrorKind.permission:
        ref.read(accountProvider.notifier).markNeedsDrivePermission();
        return true;
      case DriveErrorKind.storageFull:
      case DriveErrorKind.network:
      case DriveErrorKind.other:
        return false;
    }
  }

  /// Makes a backup and uploads it. Only after Drive has reported the stored
  /// size does it count as the last successful backup.
  Future<void> backUp() async {
    if (state.busy) return;
    if (!ref.read(accountProvider).canUseDrive) {
      state = state.copyWith(
        backup: DriveBackupStatus.requiresAttention,
        backupMessage:
            'Connect your Google account and allow Drive access first.',
      );
      return;
    }
    state = state.copyWith(
      backup: DriveBackupStatus.inProgress,
      clearBackupMessage: true,
    );
    final result = await _drive.backUp();
    if (result case Err(:final failure)) {
      final attention = _needsAttention(failure);
      await _read();
      state = state.copyWith(
        backup: attention
            ? DriveBackupStatus.requiresAttention
            : DriveBackupStatus.failed,
        backupMessage: failure.message,
      );
      return;
    }
    await _read();
    state = state.copyWith(backup: DriveBackupStatus.successful);
  }

  /// The backups in Drive, newest first, or `null` if they could not be
  /// listed (the reason is in [DriveSyncState.restoreMessage]).
  Future<List<DriveBackupFile>?> loadBackups() async {
    if (state.busy) return null;
    state = state.copyWith(
      restore: DriveRestoreStatus.loadingBackups,
      clearRestoreMessage: true,
    );
    final result = await _drive.list();
    if (result case Err(:final failure)) {
      _needsAttention(failure);
      state = state.copyWith(
        restore: DriveRestoreStatus.failed,
        restoreMessage: failure.message,
      );
      return null;
    }
    state = state.copyWith(restore: DriveRestoreStatus.idle);
    return (result as Ok<List<DriveBackupFile>>).value;
  }

  /// Fetches and checks [file]. Nothing on the phone changes.
  Future<DriveRestorePrep> prepareRestore(DriveBackupFile file) async {
    if (state.busy) {
      return const DriveRestorePrep.failed('Please wait for the current task.');
    }
    await _discard();
    state = state.copyWith(
      restore: DriveRestoreStatus.downloading,
      clearRestoreMessage: true,
    );
    final result = await _drive.download(file);
    if (result case Err(:final failure)) {
      _needsAttention(failure);
      return _fail(failure.message);
    }
    _download = (result as Ok<DownloadedBackup>).value;
    if (_download!.needsPassword) {
      state = state.copyWith(restore: DriveRestoreStatus.idle);
      return const DriveRestorePrep.needsPassword();
    }
    return _prepare(null);
  }

  /// For backups made before Drive backups stopped using a password.
  Future<DriveRestorePrep> providePassword(String password) async {
    if (_download == null) {
      return const DriveRestorePrep.failed('Choose the backup again.');
    }
    return _prepare(password);
  }

  Future<DriveRestorePrep> _prepare(String? password) async {
    final download = _download!;
    state = state.copyWith(
      restore: DriveRestoreStatus.validating,
      clearRestoreMessage: true,
    );
    final result = await _drive.prepare(download, password: password);
    if (result case Err(:final failure)) {
      if (download.needsPassword) {
        state = state.copyWith(restore: DriveRestoreStatus.idle);
        return DriveRestorePrep.needsPassword(message: failure.message);
      }
      await _discard();
      return _fail(failure.message);
    }
    state = state.copyWith(restore: DriveRestoreStatus.idle);
    return DriveRestorePrep.ready((result as Ok<BackupSummary>).value);
  }

  DriveRestorePrep _fail(String message) {
    state = state.copyWith(
      restore: DriveRestoreStatus.failed,
      restoreMessage: message,
    );
    return DriveRestorePrep.failed(message);
  }

  Future<void> _discard() async {
    _download = null;
    try {
      await ref.read(backupServiceProvider).cancelRestore();
    } on Object catch (e) {
      _log.error('discard-staged', e);
    }
    await _drive.discardDownload();
  }

  /// The user chose not to go on.
  Future<void> cancelRestore() async {
    await _discard();
    state = state.copyWith(
      restore: DriveRestoreStatus.idle,
      clearRestoreMessage: true,
    );
  }

  /// Replaces the data with the prepared backup. Call only after the user
  /// confirmed. Either all of it is replaced or none of it.
  Future<void> applyRestore() async {
    if (state.restore == DriveRestoreStatus.restoring) return;
    state = state.copyWith(
      restore: DriveRestoreStatus.restoring,
      clearRestoreMessage: true,
    );
    try {
      await ref.read(backupServiceProvider).scheduleRestore();
      await _finish();
    } on Object catch (e) {
      _log.error('apply', e);
      await _discard();
      _fail('The restore could not be done. Your data was not changed.');
    }
  }

  /// Goes back to the data from before the last restore.
  Future<void> undoRestore() async {
    if (state.busy) return;
    state = state.copyWith(
      restore: DriveRestoreStatus.restoring,
      clearRestoreMessage: true,
    );
    try {
      final scheduled = await ref.read(backupServiceProvider).scheduleUndo();
      if (scheduled case Err(:final failure)) {
        _fail(failure.message);
        return;
      }
      await _finish();
    } on Object catch (e) {
      _log.error('undo', e);
      await _read();
      _fail('Going back could not be done. Your data was not changed.');
    }
  }

  Future<void> _finish() async {
    final outcome = await ref.read(restoreApplierProvider).apply();
    _download = null;
    try {
      await _drive.discardDownload();
    } on Object catch (e) {
      _log.error('discard-download', e);
    }
    if (outcome?.status == RestoreStatus.applied) {
      await _read();
      state = state.copyWith(
        restore: DriveRestoreStatus.successful,
        restoreMessage: 'Your data was restored.',
      );
    } else if (outcome == null &&
        (await ref.read(backupServiceProvider).status()).restorePending) {
      // The data could not be swapped while the app was open. The restore is
      // kept and happens when the app is opened again.
      await _read();
      state = state.copyWith(
        restore: DriveRestoreStatus.idle,
        restoreMessage: restartNeededMessage,
      );
    } else {
      await _read();
      _fail('The restore did not finish, so your data is as it was before.');
    }
  }

  /// Back to the idle state after a result has been shown.
  void clearRestoreResult() => state = state.copyWith(
    restore: DriveRestoreStatus.idle,
    clearRestoreMessage: true,
  );
}

final driveSyncProvider = NotifierProvider<DriveSyncController, DriveSyncState>(
  DriveSyncController.new,
);
