import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:finance_planner/core/database/app_database.dart';
import 'package:finance_planner/core/errors/result.dart';
import 'package:finance_planner/features/backup/data/backup_engine.dart';
import 'package:finance_planner/features/backup/data/backup_service.dart';
import 'package:finance_planner/features/backup/data/drive_access.dart';
import 'package:finance_planner/features/backup/data/drive_backup_service.dart';
import 'package:finance_planner/features/backup/data/restore_swap.dart';
import 'package:finance_planner/features/backup/domain/backup_models.dart';
import 'package:finance_planner/features/backup/domain/drive_models.dart';
import 'package:flutter_test/flutter_test.dart';

Future<R> _inPlace<R>(FutureOr<R> Function() computation) async =>
    computation();

/// Google Drive in memory.
class _FakeDrive implements DriveBackupClient {
  final Map<String, (DriveBackupFile, List<int>)> stored = {};
  bool failUpload = false;
  bool failDownload = false;

  /// Reports a different size than was sent.
  bool shortUpload = false;
  int closed = 0;
  int _next = 0;

  @override
  Future<List<DriveBackupFile>> list() async {
    final all = [for (final e in stored.values) e.$1]
      ..sort((a, b) => b.modifiedUtcMillis.compareTo(a.modifiedUtcMillis));
    return all;
  }

  @override
  Future<DriveBackupFile> upload(
    File file, {
    required String name,
    Map<String, String> properties = const {},
  }) async {
    if (failUpload) throw const DriveException('Google Drive is full.');
    final bytes = await file.readAsBytes();
    final id = 'f${_next++}';
    final entry = DriveBackupFile(
      id: id,
      name: name,
      sizeBytes: shortUpload ? bytes.length - 1 : bytes.length,
      modifiedUtcMillis: _next,
      appVersion: properties['appVersion'],
      formatVersion: int.tryParse(properties['format'] ?? ''),
      locked: properties['locked'] == 'true',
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
  Future<DriveBackupClient> client() async {
    if (!signedIn) {
      throw const DriveException(
        'Connect Google Drive first.',
        kind: DriveErrorKind.authExpired,
      );
    }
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
      appVersion: () async => '1.2.3',
    );
  });

  tearDown(() async {
    await db.close();
    dir.deleteSync(recursive: true);
  });

  group('backing up to Drive', () {
    test('uploads an unlocked file and notes it', () async {
      final result = await service().backUp();
      final stored = (result as Ok<DriveBackupFile>).value;
      expect(stored.name, endsWith('.fpbk'));
      expect(stored.appVersion, '1.2.3');
      expect(stored.locked, isFalse);
      expect(drive.stored, hasLength(1));
      expect(drive.closed, 1);
      final status = await backups.status();
      expect(status.lastDriveBackup, isNotNull);
      expect(status.lastDriveBackup!.sizeBytes, stored.sizeBytes);
      // The local copy is not left behind.
      expect(Directory('${paths.workRoot.path}/out').existsSync(), isFalse);
    });

    test('needs no password and can be opened without one', () async {
      await service().backUp();
      final bytes = drive.stored.values.single.$2;
      expect(String.fromCharCodes(bytes.take(4)), 'FPBP');
      final file = File('${dir.path}/probe.fpbk')..writeAsBytesSync(bytes);
      expect(await backupNeedsPassword(file), isFalse);
    });

    test('keeps only the newest few', () async {
      final drives = service(keep: 2);
      for (var i = 0; i < 4; i++) {
        clock = clock.add(const Duration(hours: 1));
        expect(await drives.backUp(), isA<Ok<DriveBackupFile>>());
      }
      expect(drive.stored.keys.toSet(), {'f2', 'f3'});
    });

    test('a full Drive is reported and logged as failed', () async {
      drive.failUpload = true;
      final result = await service().backUp();
      expect(
        (result as Err<DriveBackupFile>).failure.message,
        'Google Drive is full.',
      );
      expect(drive.closed, 1);
      final status = await backups.status();
      expect(status.lastDriveBackup, isNull);
      final history = await backups.history('google_drive');
      expect(history.single.ok, isFalse);
    });

    test('a failed backup keeps the earlier success as the last one', () async {
      final drives = service();
      final first = (await drives.backUp() as Ok<DriveBackupFile>).value;
      final before = (await backups.status()).lastDriveBackup!;
      clock = clock.add(const Duration(hours: 1));
      drive.failUpload = true;
      expect(await drives.backUp(), isA<Err<DriveBackupFile>>());
      final after = (await backups.status()).lastDriveBackup!;
      expect(after.atUtcMillis, before.atUtcMillis);
      expect(after.sizeBytes, first.sizeBytes);
      final history = await backups.history('google_drive');
      expect(history.map((e) => e.ok), [false, true]);
    });

    test(
      'an upload that cannot be verified is discarded and not counted',
      () async {
        drive.shortUpload = true;
        final result = await service().backUp();
        expect(result, isA<Err<DriveBackupFile>>());
        expect(drive.stored, isEmpty);
        expect((await backups.status()).lastDriveBackup, isNull);
      },
    );

    test('without a connected account it says so with the reason', () async {
      access.signedIn = false;
      final result = await service().backUp();
      final failure = (result as Err<DriveBackupFile>).failure;
      expect(failure.message, 'Connect Google Drive first.');
      expect(failure, isA<DriveFailure>());
      expect((failure as DriveFailure).kind, DriveErrorKind.authExpired);
    });
  });

  group('listing', () {
    test('newest first', () async {
      final drives = service();
      await drives.backUp();
      clock = clock.add(const Duration(hours: 1));
      await drives.backUp();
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
        ((await service().backUp()) as Ok<DriveBackupFile>).value;

    test('downloads, checks and prepares without a password', () async {
      final file = await uploaded();
      final drives = service();
      final downloaded =
          (await drives.download(file) as Ok<DownloadedBackup>).value;
      expect(downloaded.needsPassword, isFalse);
      final result = await drives.prepare(downloaded);
      expect(result, isA<Ok<BackupSummary>>());
      expect((result as Ok<BackupSummary>).value.appVersion, '1.2.3');
      expect(paths.staged.existsSync(), isTrue);
      // Nothing is scheduled: restoring needs a separate, explicit step.
      expect((await backups.status()).restorePending, isFalse);
      await drives.discardDownload();
      expect(
        Directory('${paths.workRoot.path}/download').existsSync(),
        isFalse,
      );
    });

    test('an older locked backup asks for its password', () async {
      final made =
          (await backups.createBackup('correct horse') as Ok<CreatedBackup>)
              .value;
      final locked = File(made.path);
      final id = 'old';
      drive.stored[id] = (
        DriveBackupFile(
          id: id,
          name: 'old.fpbk',
          sizeBytes: locked.lengthSync(),
          modifiedUtcMillis: 1,
        ),
        locked.readAsBytesSync(),
      );
      final drives = service();
      final downloaded =
          (await drives.download(drive.stored[id]!.$1) as Ok<DownloadedBackup>)
              .value;
      expect(downloaded.needsPassword, isTrue);
      final wrong = await drives.prepare(downloaded, password: 'nope');
      expect(
        (wrong as Err<BackupSummary>).failure.message,
        contains('password'),
      );
      final right = await drives.prepare(downloaded, password: 'correct horse');
      expect(right, isA<Ok<BackupSummary>>());
    });

    test('a failed download is reported and cleaned up', () async {
      final file = await uploaded();
      drive.failDownload = true;
      final result = await service().download(file);
      expect(
        (result as Err<DownloadedBackup>).failure.message,
        'Download failed.',
      );
      expect(
        Directory('${paths.workRoot.path}/download').existsSync(),
        isFalse,
      );
    });
  });
}
