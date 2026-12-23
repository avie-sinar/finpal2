import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:finance_planner/core/database/app_database.dart';
import 'package:finance_planner/core/errors/result.dart';
import 'package:finance_planner/features/backup/data/backup_service.dart';
import 'package:finance_planner/features/backup/data/drive_access.dart';
import 'package:finance_planner/features/backup/data/drive_backup_service.dart';
import 'package:finance_planner/features/backup/data/restore_swap.dart';
import 'package:finance_planner/features/backup/domain/backup_models.dart';
import 'package:finance_planner/features/backup/domain/drive_models.dart';
import 'package:flutter_test/flutter_test.dart';

const _password = 'correct horse';

Future<R> _inPlace<R>(FutureOr<R> Function() computation) async =>
    computation();

/// Google Drive in memory.
class _FakeDrive implements DriveBackupClient {
  final Map<String, (DriveBackupFile, List<int>)> stored = {};
  bool failUpload = false;
  bool failDownload = false;
  int closed = 0;
  int _next = 0;

  @override
  Future<List<DriveBackupFile>> list() async {
    final all = [for (final e in stored.values) e.$1]
      ..sort((a, b) => b.modifiedUtcMillis.compareTo(a.modifiedUtcMillis));
    return all;
  }

  @override
  Future<DriveBackupFile> upload(File file, {required String name}) async {
    if (failUpload) throw const DriveException('Google Drive is full.');
    final bytes = await file.readAsBytes();
    final id = 'f${_next++}';
    final entry = DriveBackupFile(
      id: id,
      name: name,
      sizeBytes: bytes.length,
      modifiedUtcMillis: _next,
    );
    stored[id] = (entry, bytes);
    return entry;
  }

  @override
  Future<void> download(String id, File target) async {
    if (failDownload) throw const DriveException('Download failed.');
    await target.writeAsBytes(stored[id]!.$2);
  }

  @override
  Future<void> delete(String id) async => stored.remove(id);

  @override
  void close() => closed++;
}

class _FakeAccess implements DriveAccess {
  _FakeAccess(this.drive);

  final _FakeDrive drive;
  bool signedIn = true;

  @override
  Future<String?> currentAccount() async => signedIn ? 'me@example.com' : null;

  @override
  Future<String> signIn() async => 'me@example.com';

  @override
  Future<void> signOut() async => signedIn = false;

  @override
  Future<DriveBackupClient> client() async {
    if (!signedIn) throw const DriveException('Connect Google Drive first.');
    return drive;
  }
}

void main() {
  late Directory dir;
  late BackupPaths paths;
  late AppDatabase db;
  late _FakeDrive drive;
  late _FakeAccess access;
  late BackupService backups;
  var clock = DateTime.utc(2026, 12, 22, 8, 30);

  DriveBackupService service({int keep = 3}) => DriveBackupService(
    backups: backups,
    access: access,
    paths: () async => paths,
    keep: keep,
  );

  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  setUp(() async {
    clock = DateTime.utc(2026, 12, 22, 8, 30);
    dir = Directory.systemTemp.createTempSync('drive_backup_test');
    paths = BackupPaths(
      database: File('${dir.path}/live/app.sqlite'),
      filesRoot: Directory('${dir.path}/live/store'),
      workRoot: Directory('${dir.path}/work'),
    );
    paths.database.parent.createSync(recursive: true);
    db = AppDatabase(NativeDatabase(paths.database));
    drive = _FakeDrive();
    access = _FakeAccess(drive);
    backups = BackupService(
      database: db,
      paths: () async => paths,
      runner: _inPlace,
      kdfIterations: 1000,
      chunkSize: 4096,
      now: () => clock,
    );
  });

  tearDown(() async {
    await db.close();
    dir.deleteSync(recursive: true);
  });

  group('backing up to Drive', () {
    test('uploads the locked file and notes it', () async {
      final result = await service().backUp(_password);
      final stored = (result as Ok<DriveBackupFile>).value;
      expect(stored.name, endsWith('.fpbk'));
      expect(drive.stored, hasLength(1));
      expect(drive.closed, 1);
      final status = await backups.status();
      expect(status.lastDriveBackup, isNotNull);
      expect(status.lastDriveBackup!.sizeBytes, stored.sizeBytes);
    });

    test('what Drive receives is not readable without the password', () async {
      await service().backUp(_password);
      final bytes = drive.stored.values.single.$2;
      expect(String.fromCharCodes(bytes.take(4)), 'FPBK');
      expect(String.fromCharCodes(bytes).contains('finance_planner'), isFalse);
    });

    test('keeps only the newest few', () async {
      final drives = service(keep: 2);
      for (var i = 0; i < 4; i++) {
        clock = clock.add(const Duration(hours: 1));
        expect(await drives.backUp(_password), isA<Ok<DriveBackupFile>>());
      }
      expect(drive.stored.keys.toSet(), {'f2', 'f3'});
    });

    test('a full Drive is reported and logged as failed', () async {
      drive.failUpload = true;
      final result = await service().backUp(_password);
      expect(
        (result as Err<DriveBackupFile>).failure.message,
        'Google Drive is full.',
      );
      expect(drive.closed, 1);
      final status = await backups.status();
      expect(status.lastDriveBackup, isNull);
      final rows = await db.select(db.backupHistory).get();
      expect(
        rows.where((r) => r.location == 'google_drive').single.status,
        'failed',
      );
    });

    test('without a connected account it says so', () async {
      access.signedIn = false;
      final result = await service().backUp(_password);
      expect(
        (result as Err<DriveBackupFile>).failure.message,
        'Connect Google Drive first.',
      );
    });
  });

  group('listing', () {
    test('newest first', () async {
      final drives = service();
      await drives.backUp(_password);
      clock = clock.add(const Duration(hours: 1));
      await drives.backUp(_password);
      final listed = (await drives.list() as Ok<List<DriveBackupFile>>).value;
      expect(listed.map((f) => f.id), ['f1', 'f0']);
    });

    test('without an account it says so', () async {
      access.signedIn = false;
      expect(await service().list(), isA<Err<List<DriveBackupFile>>>());
    });
  });

  group('restoring from Drive', () {
    Future<DriveBackupFile> uploaded() async =>
        ((await service().backUp(_password)) as Ok<DriveBackupFile>).value;

    test('downloads, checks and prepares, then cleans up', () async {
      final file = await uploaded();
      final result = await service().prepareRestore(file, _password);
      expect(result, isA<Ok<BackupSummary>>());
      expect(
        Directory('${paths.workRoot.path}/download').existsSync(),
        isFalse,
      );
      expect(paths.staged.existsSync(), isTrue);
      expect((await backups.status()).restorePending, isFalse);
    });

    test('the wrong password is explained', () async {
      final file = await uploaded();
      final result = await service().prepareRestore(file, 'nope');
      expect(
        (result as Err<BackupSummary>).failure.message,
        contains('password'),
      );
      expect(paths.staged.existsSync(), isFalse);
      expect(
        Directory('${paths.workRoot.path}/download').existsSync(),
        isFalse,
      );
    });

    test('a failed download is reported', () async {
      final file = await uploaded();
      drive.failDownload = true;
      final result = await service().prepareRestore(file, _password);
      expect(
        (result as Err<BackupSummary>).failure.message,
        'Download failed.',
      );
      expect(
        Directory('${paths.workRoot.path}/download').existsSync(),
        isFalse,
      );
    });
  });
}
