import 'package:finance_planner/features/backup/data/drive_sync_controller.dart';
import 'package:finance_planner/features/backup/domain/backup_models.dart';
import 'package:finance_planner/features/backup/domain/drive_models.dart';
import 'package:finance_planner/features/backup/domain/drive_sync_state.dart';

/// A [DriveSyncController] that needs no database or Google, with its answers
/// set by the test and its calls recorded.
class FakeDriveSync extends DriveSyncController {
  FakeDriveSync({
    this.initial = const DriveSyncState(loaded: true),
    this.backups = const [],
    this.prep,
  });

  final DriveSyncState initial;
  List<DriveBackupFile> backups;
  DriveRestorePrep? prep;

  int backUps = 0;
  int restoresApplied = 0;
  int cancels = 0;
  int undos = 0;
  String? passwordGiven;

  @override
  DriveSyncState build() => initial;

  @override
  Future<void> refresh() async {}

  @override
  Future<void> backUp() async {
    backUps++;
    state = state.copyWith(
      backup: DriveBackupStatus.successful,
      lastSuccess: const LastBackupInfo(
        atUtcMillis: 1767000000000,
        sizeBytes: 2048,
      ),
    );
  }

  @override
  Future<List<DriveBackupFile>?> loadBackups() async => backups;

  @override
  Future<DriveRestorePrep> prepareRestore(DriveBackupFile file) async =>
      prep ??
      const DriveRestorePrep.ready(
        BackupSummary(
          createdAtUtcMillis: 1767000000000,
          fileCount: 3,
          appVersion: '1.2.3',
        ),
      );

  @override
  Future<DriveRestorePrep> providePassword(String password) async {
    passwordGiven = password;
    return const DriveRestorePrep.ready(
      BackupSummary(createdAtUtcMillis: 1767000000000, fileCount: 3),
    );
  }

  @override
  Future<void> applyRestore() async {
    restoresApplied++;
    state = state.copyWith(
      restore: DriveRestoreStatus.successful,
      restoreMessage: 'Your data was restored.',
    );
  }

  @override
  Future<void> cancelRestore() async => cancels++;

  @override
  Future<void> undoRestore() async => undos++;
}
