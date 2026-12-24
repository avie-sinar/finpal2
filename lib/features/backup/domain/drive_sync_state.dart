import 'package:finance_planner/features/backup/domain/backup_models.dart';

/// Where the cloud backup stands. Separate from the Google account's state:
/// a connected account says nothing about whether data has been backed up.
enum DriveBackupStatus {
  neverBackedUp,
  inProgress,
  successful,
  failed,

  /// Needs the user to do something first (sign in again, allow Drive).
  requiresAttention,
}

enum DriveRestoreStatus {
  idle,
  loadingBackups,
  downloading,
  validating,
  restoring,
  successful,
  failed,
}

class DriveSyncState {
  const DriveSyncState({
    this.backup = DriveBackupStatus.neverBackedUp,
    this.restore = DriveRestoreStatus.idle,
    this.lastSuccess,
    this.backupMessage,
    this.restoreMessage,
    this.history = const [],
    this.loaded = false,
    this.canUndo = false,
  });

  final DriveBackupStatus backup;
  final DriveRestoreStatus restore;

  /// The last backup that reached Drive and was checked. A failed attempt
  /// never changes this.
  final LastBackupInfo? lastSuccess;
  final String? backupMessage;
  final String? restoreMessage;
  final List<HistoryEntry> history;

  /// The history has been read at least once.
  final bool loaded;

  /// The data from before the last restore is still kept.
  final bool canUndo;

  bool get busy =>
      backup == DriveBackupStatus.inProgress ||
      restore == DriveRestoreStatus.loadingBackups ||
      restore == DriveRestoreStatus.downloading ||
      restore == DriveRestoreStatus.validating ||
      restore == DriveRestoreStatus.restoring;

  DriveSyncState copyWith({
    DriveBackupStatus? backup,
    DriveRestoreStatus? restore,
    LastBackupInfo? lastSuccess,
    String? backupMessage,
    String? restoreMessage,
    List<HistoryEntry>? history,
    bool? loaded,
    bool? canUndo,
    bool clearBackupMessage = false,
    bool clearRestoreMessage = false,
  }) {
    return DriveSyncState(
      backup: backup ?? this.backup,
      restore: restore ?? this.restore,
      lastSuccess: lastSuccess ?? this.lastSuccess,
      backupMessage: clearBackupMessage
          ? null
          : (backupMessage ?? this.backupMessage),
      restoreMessage: clearRestoreMessage
          ? null
          : (restoreMessage ?? this.restoreMessage),
      history: history ?? this.history,
      loaded: loaded ?? this.loaded,
      canUndo: canUndo ?? this.canUndo,
    );
  }
}

enum RestorePrepKind { ready, needsPassword, failed }

/// The result of fetching and checking a backup before it is restored.
class DriveRestorePrep {
  const DriveRestorePrep.ready(BackupSummary this.summary)
    : kind = RestorePrepKind.ready,
      message = null;

  const DriveRestorePrep.needsPassword({this.message})
    : kind = RestorePrepKind.needsPassword,
      summary = null;

  const DriveRestorePrep.failed(String this.message)
    : kind = RestorePrepKind.failed,
      summary = null;

  final RestorePrepKind kind;
  final BackupSummary? summary;
  final String? message;
}
