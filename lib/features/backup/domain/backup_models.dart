import 'package:finance_planner/features/backup/data/restore_swap.dart';

/// The shortest password a backup may have.
const int minBackupPasswordLength = 8;

/// `null` if [password] may be used, otherwise what to tell the user.
String? validateBackupPassword(String password) {
  if (password.length < minBackupPasswordLength) {
    return 'Use at least $minBackupPasswordLength characters.';
  }
  return null;
}

/// A backup file that was just made.
class CreatedBackup {
  const CreatedBackup({
    required this.path,
    required this.sizeBytes,
    required this.fileCount,
    required this.createdAtUtcMillis,
    required this.schemaVersion,
    this.appVersion,
  });

  final String path;
  final int sizeBytes;
  final int fileCount;
  final int createdAtUtcMillis;
  final int schemaVersion;
  final String? appVersion;
}

/// What a backup file holds, as shown before a restore is confirmed.
class BackupSummary {
  const BackupSummary({
    required this.createdAtUtcMillis,
    required this.fileCount,
    this.schemaVersion,
    this.appVersion,
  });

  final int createdAtUtcMillis;
  final int fileCount;
  final int? schemaVersion;
  final String? appVersion;
}

/// One line of the backup history.
class HistoryEntry {
  const HistoryEntry({
    required this.atUtcMillis,
    required this.sizeBytes,
    required this.ok,
  });

  final int atUtcMillis;
  final int sizeBytes;
  final bool ok;
}

class LastBackupInfo {
  const LastBackupInfo({required this.atUtcMillis, required this.sizeBytes});

  final int atUtcMillis;
  final int sizeBytes;
}

/// What the Backup & restore screen shows.
class BackupStatus {
  const BackupStatus({
    this.lastBackup,
    this.lastDriveBackup,
    this.restorePending = false,
    this.hasSafetyCopy = false,
    this.lastRestore,
  });

  final LastBackupInfo? lastBackup;
  final LastBackupInfo? lastDriveBackup;

  /// A restore is prepared and applies the next time the app starts.
  final bool restorePending;

  /// The data from before the last restore is still kept, so it can be undone.
  final bool hasSafetyCopy;
  final RestoreOutcome? lastRestore;
}
