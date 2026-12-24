import 'package:finance_planner/core/theme/app_theme.dart';
import 'package:finance_planner/core/theme/appearance_controller.dart';
import 'package:finance_planner/core/theme/appearance_settings.dart';
import 'package:finance_planner/features/account/data/account_controller.dart';
import 'package:finance_planner/features/backup/data/drive_sync_controller.dart';
import 'package:finance_planner/features/backup/domain/backup_models.dart';
import 'package:finance_planner/features/backup/domain/drive_models.dart';
import 'package:finance_planner/features/backup/domain/drive_sync_state.dart';
import 'package:finance_planner/features/backup/presentation/cloud_backup_section.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/fake_drive_sync.dart';
import '../../support/fake_google_auth.dart';

final ThemeData _theme = AppTheme.build(
  const AppearanceSettings(),
  Brightness.light,
);

const _file = DriveBackupFile(
  id: 'f1',
  name: 'finance-planner-2026.fpbk',
  sizeBytes: 4096,
  modifiedUtcMillis: 1767000000000,
  appVersion: '1.2.3',
  formatVersion: 1,
);

Future<FakeDriveSync> _open(
  WidgetTester tester, {
  DriveSyncState initial = const DriveSyncState(loaded: true),
  bool drivePermission = true,
  DriveRestorePrep? prep,
}) async {
  tester.view.physicalSize = const Size(800, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final fake = FakeDriveSync(initial: initial, backups: [_file], prep: prep);
  final auth = FakeGoogleAuth()
    ..session = avie
    ..drivePermission = drivePermission;
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        googleAuthProvider.overrideWithValue(auth),
        sharedPreferencesProvider.overrideWithValue(prefs),
        driveSyncProvider.overrideWith(() => fake),
      ],
      child: MaterialApp(
        theme: _theme,
        home: const Scaffold(
          body: SingleChildScrollView(child: CloudBackupSection()),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return fake;
}

void main() {
  testWidgets('a new backup state says never backed up', (tester) async {
    await _open(tester);
    expect(find.text('Never backed up'), findsOneWidget);
    expect(find.text('No successful backup yet.'), findsOneWidget);
  });

  testWidgets('Back up now makes a backup', (tester) async {
    final fake = await _open(tester);
    await tester.tap(find.text('Back up now'));
    await tester.pumpAndSettle();
    expect(fake.backUps, 1);
    expect(find.text('Successful'), findsOneWidget);
    expect(find.textContaining('Last successful backup'), findsOneWidget);
  });

  testWidgets('without Drive permission nothing can be started', (
    tester,
  ) async {
    final fake = await _open(tester, drivePermission: false);
    await tester.tap(find.text('Back up now'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(fake.backUps, 0);
  });

  testWidgets('a failed backup shows its reason and the last success', (
    tester,
  ) async {
    await _open(
      tester,
      initial: const DriveSyncState(
        loaded: true,
        backup: DriveBackupStatus.failed,
        lastSuccess: LastBackupInfo(
          atUtcMillis: 1767000000000,
          sizeBytes: 2048,
        ),
        backupMessage: 'Google Drive is full.',
        history: [
          HistoryEntry(atUtcMillis: 1767100000000, sizeBytes: 0, ok: false),
        ],
      ),
    );
    expect(find.text('Failed'), findsWidgets);
    expect(find.text('Google Drive is full.'), findsOneWidget);
    expect(find.textContaining('Last successful backup'), findsOneWidget);
    expect(find.text('Try backup again'), findsOneWidget);
  });

  testWidgets('restoring needs an explicit confirmation with the warning', (
    tester,
  ) async {
    final fake = await _open(tester);
    await tester.tap(find.text('Restore from Google Drive'));
    await tester.pumpAndSettle();
    // The list of backups, with details.
    expect(find.textContaining('finance-planner-2026.fpbk'), findsOneWidget);
    expect(find.textContaining('App 1.2.3'), findsOneWidget);
    await tester.tap(find.textContaining('finance-planner-2026.fpbk'));
    await tester.pumpAndSettle();
    expect(find.text(restoreWarning), findsOneWidget);
    expect(fake.restoresApplied, 0);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(fake.restoresApplied, 0);
    expect(fake.cancels, 1);
  });

  testWidgets('Confirm Restore applies the restore', (tester) async {
    final fake = await _open(tester);
    await tester.tap(find.text('Restore from Google Drive'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('finance-planner-2026.fpbk'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm Restore'));
    await tester.pumpAndSettle();
    expect(fake.restoresApplied, 1);
  });

  testWidgets('an empty Drive is explained', (tester) async {
    final fake = await _open(tester);
    fake.backups = [];
    await tester.tap(find.text('Restore from Google Drive'));
    await tester.pumpAndSettle();
    expect(
      find.text('There are no backups in Google Drive yet.'),
      findsOneWidget,
    );
    expect(fake.restoresApplied, 0);
  });

  testWidgets('going back to earlier data is offered after a restore', (
    tester,
  ) async {
    final fake = await _open(
      tester,
      initial: const DriveSyncState(loaded: true, canUndo: true),
    );
    await tester.tap(find.text('Go back to the earlier data'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Go back'));
    await tester.pumpAndSettle();
    expect(fake.undos, 1);
  });
}
