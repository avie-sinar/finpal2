import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:finance_planner/core/database/app_database.dart';
import 'package:finance_planner/core/theme/appearance_controller.dart';
import 'package:finance_planner/features/account/data/account_controller.dart';
import 'package:finance_planner/features/account/domain/account_models.dart';
import 'package:finance_planner/features/backup/data/backup_providers.dart';
import 'package:finance_planner/features/backup/data/backup_service.dart';
import 'package:finance_planner/features/backup/data/drive_access.dart';
import 'package:finance_planner/features/backup/data/drive_backup_service.dart';
import 'package:finance_planner/features/backup/data/drive_sync_controller.dart';
import 'package:finance_planner/features/backup/data/restore_applier.dart';
import 'package:finance_planner/features/backup/data/restore_swap.dart';
import 'package:finance_planner/features/backup/domain/drive_models.dart';
import 'package:finance_planner/features/backup/domain/drive_sync_state.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/fake_google_auth.dart';

Future<R> _inPlace<R>(FutureOr<R> Function() computation) async =>
    computation();

class _Drive implements DriveBackupClient {
  final Map<String, (DriveBackupFile, List<int>)> stored = {};
  Object? uploadError;
  int _n = 0;

  @override
  Future<List<DriveBackupFile>> list() async => [
    for (final e in stored.values) e.$1,
  ];

  @override
  Future<DriveBackupFile> upload(
    File file, {
    required String name,
    Map<String, String> properties = const {},
  }) async {
    if (uploadError != null) throw uploadError!;
    final bytes = await file.readAsBytes();
    final id = 'f${_n++}';
    final f = DriveBackupFile(
      id: id,
      name: name,
      sizeBytes: bytes.length,
      modifiedUtcMillis: _n,
    );
    stored[id] = (f, bytes);
    return f;
  }

  @override
  Future<void> download(String id, File target) async =>
      target.writeAsBytes(stored[id]!.$2);

  @override
  Future<void> delete(String id) async => stored.remove(id);

  @override
  void close() {}
}

class _Access implements DriveAccess {
  _Access(this.drive);
  final _Drive drive;

  @override
  Future<DriveBackupClient> client() async => drive;
}

class _Applier implements RestoreApplier {
  _Applier(this.paths);
  final BackupPaths paths;
  int applied = 0;
  RestoreStatus status = RestoreStatus.applied;

  @override
  Future<RestoreOutcome?> apply() async {
    applied++;
    // The real one swaps the files; here the marker must exist.
    expect(await hasPendingRestore(paths), isTrue);
    await cancelPendingRestore(paths);
    return RestoreOutcome(status, 1);
  }
}

void main() {
  late Directory dir;
  late BackupPaths paths;
  late AppDatabase db;
  late _Drive drive;
  late FakeGoogleAuth auth;
  late _Applier applier;
  late ProviderContainer container;

  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  Future<void> signedIn() async {
    container.read(accountProvider);
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);
  }

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('sync_controller_test');
    paths = BackupPaths(
      database: File('${dir.path}/live/app.sqlite'),
      filesRoot: Directory('${dir.path}/live/store'),
      workRoot: Directory('${dir.path}/work'),
    );
    paths.database.parent.createSync(recursive: true);
    db = AppDatabase(NativeDatabase(paths.database));
    drive = _Drive();
    auth = FakeGoogleAuth()..session = avie;
    applier = _Applier(paths);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final backups = BackupService(
      database: db,
      paths: () async => paths,
      runner: _inPlace,
      kdfIterations: 1000,
      chunkSize: 4096,
    );
    container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        googleAuthProvider.overrideWithValue(auth),
        backupServiceProvider.overrideWithValue(backups),
        driveBackupServiceProvider.overrideWithValue(
          DriveBackupService(
            backups: backups,
            access: _Access(drive),
            paths: () async => paths,
          ),
        ),
        restoreApplierProvider.overrideWithValue(applier),
      ],
    );
  });

  tearDown(() async {
    container.dispose();
    await db.close();
    dir.deleteSync(recursive: true);
  });

  DriveSyncController sync() => container.read(driveSyncProvider.notifier);
  DriveSyncState state() => container.read(driveSyncProvider);

  test('starts with nothing backed up', () async {
    await signedIn();
    await sync().refresh();
    expect(state().backup, DriveBackupStatus.neverBackedUp);
    expect(state().lastSuccess, isNull);
    expect(state().loaded, isTrue);
  });

  test('signing in does not back up or restore anything', () async {
    await signedIn();
    expect(drive.stored, isEmpty);
    expect(applier.applied, 0);
    expect(state().restore, DriveRestoreStatus.idle);
  });

  test('a backup succeeds and is remembered', () async {
    await signedIn();
    await sync().backUp();
    expect(state().backup, DriveBackupStatus.successful);
    expect(state().lastSuccess, isNotNull);
    expect(state().history.single.ok, isTrue);
    expect(drive.stored, hasLength(1));
  });

  test('a failed backup keeps the last success', () async {
    await signedIn();
    await sync().backUp();
    final before = state().lastSuccess!;
    drive.uploadError = const DriveException('Google Drive is full.');
    await sync().backUp();
    expect(state().backup, DriveBackupStatus.failed);
    expect(state().backupMessage, 'Google Drive is full.');
    expect(state().lastSuccess!.atUtcMillis, before.atUtcMillis);
    expect(state().history.first.ok, isFalse);
  });

  test(
    'an expired sign-in needs attention and reaches the account state',
    () async {
      await signedIn();
      drive.uploadError = const DriveException(
        'Sign in again.',
        kind: DriveErrorKind.authExpired,
      );
      await sync().backUp();
      expect(state().backup, DriveBackupStatus.requiresAttention);
      expect(container.read(accountProvider).status, AccountStatus.expired);
    },
  );

  test('without Drive access a backup is not attempted', () async {
    auth.drivePermission = false;
    await signedIn();
    await sync().backUp();
    expect(state().backup, DriveBackupStatus.requiresAttention);
    expect(drive.stored, isEmpty);
  });

  test('restoring: prepared, confirmed, then applied', () async {
    await signedIn();
    await sync().backUp();
    final files = (await sync().loadBackups())!;
    expect(files, hasLength(1));
    final prep = await sync().prepareRestore(files.single);
    expect(prep.kind, RestorePrepKind.ready);
    // Nothing is applied until the user confirms.
    expect(applier.applied, 0);
    expect(await hasPendingRestore(paths), isFalse);
    await sync().applyRestore();
    expect(applier.applied, 1);
    expect(state().restore, DriveRestoreStatus.successful);
  });

  test('cancelling leaves nothing behind', () async {
    await signedIn();
    await sync().backUp();
    final files = (await sync().loadBackups())!;
    await sync().prepareRestore(files.single);
    await sync().cancelRestore();
    expect(paths.staged.existsSync(), isFalse);
    expect(Directory('${paths.workRoot.path}/download').existsSync(), isFalse);
    expect(applier.applied, 0);
    expect(state().restore, DriveRestoreStatus.idle);
  });

  test('a restore that rolled back is reported as failed', () async {
    await signedIn();
    await sync().backUp();
    final files = (await sync().loadBackups())!;
    await sync().prepareRestore(files.single);
    applier.status = RestoreStatus.rolledBack;
    await sync().applyRestore();
    expect(state().restore, DriveRestoreStatus.failed);
    expect(state().restoreMessage, contains('as it was before'));
  });

  test(
    'something that is not a backup is refused before anything changes',
    () async {
      await signedIn();
      drive.stored['x'] = (
        const DriveBackupFile(
          id: 'x',
          name: 'x.fpbk',
          sizeBytes: 10,
          modifiedUtcMillis: 1,
        ),
        List<int>.filled(10, 7),
      );
      final prep = await sync().prepareRestore(drive.stored['x']!.$1);
      expect(prep.kind, RestorePrepKind.failed);
      expect(applier.applied, 0);
      expect(state().restore, DriveRestoreStatus.failed);
    },
  );
}
