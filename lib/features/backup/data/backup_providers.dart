import 'package:finance_planner/core/database/database_provider.dart';
import 'package:finance_planner/features/backup/data/backup_service.dart';
import 'package:finance_planner/features/backup/data/backup_startup.dart';
import 'package:finance_planner/features/backup/data/drive_access.dart';
import 'package:finance_planner/features/backup/data/drive_backup_service.dart';
import 'package:finance_planner/features/backup/data/google_drive_access.dart';
import 'package:finance_planner/features/backup/domain/backup_models.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final backupServiceProvider = Provider<BackupService>(
  (ref) => BackupService(
    database: ref.watch(appDatabaseProvider),
    paths: resolveBackupPaths,
  ),
);

final backupStatusProvider = FutureProvider.autoDispose<BackupStatus>(
  (ref) => ref.watch(backupServiceProvider).status(),
);

final driveAccessProvider = Provider<DriveAccess>(
  (ref) => const GoogleDriveAccess(),
);

/// The connected Google account's address, or `null`.
final driveAccountProvider = FutureProvider.autoDispose<String?>(
  (ref) => ref.watch(driveAccessProvider).currentAccount(),
);

final driveBackupServiceProvider = Provider<DriveBackupService>(
  (ref) => DriveBackupService(
    backups: ref.watch(backupServiceProvider),
    access: ref.watch(driveAccessProvider),
    paths: resolveBackupPaths,
  ),
);
