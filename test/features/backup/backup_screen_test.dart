import 'package:finance_planner/core/theme/app_theme.dart';
import 'package:finance_planner/core/theme/appearance_settings.dart';
import 'package:finance_planner/features/backup/data/backup_providers.dart';
import 'package:finance_planner/features/backup/data/backup_service.dart';
import 'package:finance_planner/features/backup/data/drive_access.dart';
import 'package:finance_planner/features/backup/data/restore_swap.dart';
import 'package:finance_planner/features/backup/domain/backup_models.dart';
import 'package:finance_planner/features/backup/domain/drive_models.dart';
import 'package:finance_planner/features/backup/presentation/backup_password_dialog.dart';
import 'package:finance_planner/features/backup/presentation/backup_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

final ThemeData _theme = AppTheme.build(
  const AppearanceSettings(),
  Brightness.light,
);

class _FakeAccess implements DriveAccess {
  _FakeAccess(this.account);

  final String? account;

  @override
  Future<String?> currentAccount() async => account;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeService implements BackupService {
  _FakeService(this.value);

  BackupStatus value;
  int cancelled = 0;

  @override
  Future<BackupStatus> status() async => value;

  @override
  Future<void> cancelRestore() async {
    cancelled++;
    value = const BackupStatus();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<_FakeService> _open(
  WidgetTester tester,
  BackupStatus status, {
  String? account,
}) async {
  tester.view.physicalSize = const Size(800, 2000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final service = _FakeService(status);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        backupServiceProvider.overrideWithValue(service),
        driveAccessProvider.overrideWithValue(_FakeAccess(account)),
      ],
      child: MaterialApp(theme: _theme, home: const BackupScreen()),
    ),
  );
  await tester.pumpAndSettle();
  return service;
}

void main() {
  group('formatting', () {
    test('sizes', () {
      expect(formatBackupSize(500), '500 B');
      expect(formatBackupSize(2048), '2 KB');
      expect(formatBackupSize(5 * 1024 * 1024), '5.0 MB');
    });
  });

  group('the screen', () {
    testWidgets('a new phone offers backup and restore only', (tester) async {
      await _open(tester, const BackupStatus());
      expect(find.text('No backup has been made yet.'), findsOneWidget);
      expect(find.text('Back up now'), findsOneWidget);
      expect(find.text('Restore from a file'), findsOneWidget);
      expect(find.text('Go back to the data from before'), findsNothing);
      expect(find.text('Restart the app to finish'), findsNothing);
    });

    testWidgets('shows the last backup', (tester) async {
      final at = DateTime.utc(2026, 12, 22, 8, 30).millisecondsSinceEpoch;
      await _open(
        tester,
        BackupStatus(
          lastBackup: LastBackupInfo(atUtcMillis: at, sizeBytes: 2048),
        ),
      );
      expect(find.textContaining('Last backup:'), findsOneWidget);
      expect(find.textContaining('2 KB'), findsOneWidget);
    });

    testWidgets('a prepared restore asks for a restart and can be cancelled', (
      tester,
    ) async {
      final service = await _open(
        tester,
        const BackupStatus(restorePending: true, hasSafetyCopy: true),
      );
      expect(find.text('Restart the app to finish'), findsOneWidget);
      // Undo is not offered while another restore waits.
      expect(find.text('Go back to the data from before'), findsNothing);
      await tester.tap(find.text('Cancel the restore'));
      await tester.pumpAndSettle();
      expect(service.cancelled, 1);
      expect(find.text('Restart the app to finish'), findsNothing);
    });

    testWidgets('offers to go back after a restore', (tester) async {
      await _open(tester, const BackupStatus(hasSafetyCopy: true));
      expect(find.text('Go back to the data from before'), findsOneWidget);
    });

    testWidgets('says when a restore did not finish', (tester) async {
      await _open(
        tester,
        BackupStatus(
          lastRestore: RestoreOutcome(
            RestoreStatus.rolledBack,
            DateTime.utc(2026, 12, 22).millisecondsSinceEpoch,
          ),
        ),
      );
      expect(find.textContaining('did not finish'), findsOneWidget);
    });
  });

  group('Google Drive', () {
    testWidgets('offers to connect when no account is connected', (
      tester,
    ) async {
      await _open(tester, const BackupStatus());
      expect(find.text('Connect Google Drive'), findsOneWidget);
      expect(find.text('Back up to Drive'), findsNothing);
    });

    testWidgets('shows the account and the Drive actions', (tester) async {
      final at = DateTime.utc(2026, 12, 22, 8, 30).millisecondsSinceEpoch;
      await _open(
        tester,
        BackupStatus(
          lastDriveBackup: LastBackupInfo(atUtcMillis: at, sizeBytes: 100),
        ),
        account: 'me@example.com',
      );
      expect(find.text('Connected as me@example.com'), findsOneWidget);
      expect(find.text('Back up to Drive'), findsOneWidget);
      expect(find.text('Restore from Drive'), findsOneWidget);
      expect(find.textContaining('Last Drive backup:'), findsOneWidget);
      expect(find.text('Connect Google Drive'), findsNothing);
    });

    test('a Drive problem carries a plain message', () {
      expect(const DriveException('x').toString(), 'x');
    });
  });

  group('the password dialog', () {
    Future<void> openDialog(
      WidgetTester tester, {
      required bool confirm,
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () =>
                  showBackupPasswordDialog(context, confirm: confirm),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    }

    testWidgets('a short password is refused', (tester) async {
      await openDialog(tester, confirm: true);
      await tester.enterText(
        find.widgetWithText(TextField, 'Password'),
        'short',
      );
      await tester.tap(find.text('Make backup'));
      await tester.pumpAndSettle();
      expect(find.text('Use at least 8 characters.'), findsOneWidget);
    });

    testWidgets('two different passwords are refused', (tester) async {
      await openDialog(tester, confirm: true);
      await tester.enterText(
        find.widgetWithText(TextField, 'Password'),
        'long enough one',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Password again'),
        'long enough two',
      );
      await tester.tap(find.text('Make backup'));
      await tester.pumpAndSettle();
      expect(find.text('The two passwords are not the same.'), findsOneWidget);
    });

    testWidgets('matching passwords close the dialog', (tester) async {
      await openDialog(tester, confirm: true);
      await tester.enterText(
        find.widgetWithText(TextField, 'Password'),
        'long enough one',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Password again'),
        'long enough one',
      );
      await tester.tap(find.text('Make backup'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
    });

    testWidgets('opening a backup asks once and needs something', (
      tester,
    ) async {
      await openDialog(tester, confirm: false);
      expect(find.widgetWithText(TextField, 'Password again'), findsNothing);
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(find.text('Enter the password.'), findsOneWidget);
    });
  });
}
