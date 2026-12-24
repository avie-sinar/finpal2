import 'dart:convert';
import 'dart:typed_data';

import 'package:finance_planner/core/database/database_provider.dart';
import 'package:finance_planner/core/theme/appearance_controller.dart';
import 'package:finance_planner/features/backup/data/backup_service.dart';
import 'package:finance_planner/features/backup/data/backup_startup.dart';
import 'package:finance_planner/features/backup/data/drive_access.dart';
import 'package:finance_planner/features/backup/data/drive_backup_service.dart';
import 'package:finance_planner/features/backup/data/google_drive_access.dart';
import 'package:finance_planner/features/backup/domain/backup_models.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';

/// The app's version, kept in each backup so a restore can show it. Tests
/// override this.
final appVersionProvider = Provider<Future<String?> Function()>(
  (ref) => () async {
    try {
      return (await PackageInfo.fromPlatform()).version;
    } on Object {
      return null;
    }
  },
);

final backupServiceProvider = Provider<BackupService>((ref) {
  final prefs = ref.watch(sharedPreferencesProvider);
  return BackupService(
    database: ref.watch(appDatabaseProvider),
    paths: resolveBackupPaths,
    appVersion: ref.watch(appVersionProvider),
    // The settings kept outside the database that travel with a backup
    // (so a restore on a new phone brings the theme back).
    preferences: () async {
      final theme = prefs.getString(appearancePrefsKey);
      if (theme == null) return null;
      return Uint8List.fromList(
        utf8.encode(jsonEncode({appearancePrefsKey: theme})),
      );
    },
  );
});

final backupStatusProvider = FutureProvider.autoDispose<BackupStatus>(
  (ref) => ref.watch(backupServiceProvider).status(),
);

final driveAccessProvider = Provider<DriveAccess>(
  (ref) => const GoogleSignInService(),
);

final driveBackupServiceProvider = Provider<DriveBackupService>(
  (ref) => DriveBackupService(
    backups: ref.watch(backupServiceProvider),
    access: ref.watch(driveAccessProvider),
    paths: resolveBackupPaths,
  ),
);
