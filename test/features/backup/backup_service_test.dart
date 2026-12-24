import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart'
    show InsertMode, Variable, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:finance_planner/core/database/app_database.dart';
import 'package:finance_planner/core/errors/result.dart';
import 'package:finance_planner/features/backup/data/backup_service.dart';
import 'package:finance_planner/features/backup/data/restore_swap.dart';
import 'package:finance_planner/features/backup/domain/backup_models.dart';
import 'package:flutter_test/flutter_test.dart';

const _password = 'correct horse';

Future<R> _inPlace<R>(FutureOr<R> Function() computation) async =>
    computation();

void main() {
  late Directory dir;
  late BackupPaths paths;
  late AppDatabase db;
  var clock = DateTime.utc(2026, 12, 22, 8, 30);

  BackupService service({BackgroundRunner runner = _inPlace}) => BackupService(
    database: db,
    paths: () async => paths,
    runner: runner,
    kdfIterations: 1000,
    chunkSize: 4096,
    now: () => clock,
  );

  Future<void> setPref(AppDatabase d, String key, String value) => d
      .into(d.applicationPreferences)
      .insert(
        ApplicationPreferencesCompanion.insert(key: key, valueJson: value),
        mode: InsertMode.insertOrReplace,
      );

  Future<String?> pref(AppDatabase d, String key) async {
    final rows = await d
        .customSelect(
          'SELECT value_json FROM application_preferences WHERE "key" = ?',
          variables: [Variable.withString(key)],
        )
        .get();
    return rows.isEmpty ? null : rows.single.read<String>('value_json');
  }

  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  setUp(() async {
    clock = DateTime.utc(2026, 12, 22, 8, 30);
    dir = Directory.systemTemp.createTempSync('backup_service_test');
    paths = BackupPaths(
      database: File('${dir.path}/live/app.sqlite'),
      filesRoot: Directory('${dir.path}/live/store'),
      workRoot: Directory('${dir.path}/work'),
    );
    paths.database.parent.createSync(recursive: true);
    db = AppDatabase(NativeDatabase(paths.database));
    await setPref(db, 'greeting', '"hello"');
    File('${paths.filesRoot.path}/files/a.txt')
      ..createSync(recursive: true)
      ..writeAsStringSync('receipt');
  });

  tearDown(() async {
    await db.close();
    dir.deleteSync(recursive: true);
  });

  test('a new phone has no backups and nothing pending', () async {
    final status = await service().status();
    expect(status.lastBackup, isNull);
    expect(status.restorePending, isFalse);
    expect(status.hasSafetyCopy, isFalse);
    expect(status.lastRestore, isNull);
  });

  group('backups without a password', () {
    test('can be made, checked and prepared without one', () async {
      final made =
          ((await service().createBackup(null, record: false))
                  as Ok<CreatedBackup>)
              .value;
      expect(File(made.path).existsSync(), isTrue);
      expect(made.schemaVersion, AppDatabase.currentSchemaVersion);
      // record: false leaves no history.
      expect(await service().history('local'), isEmpty);
      final prepared = await service().prepareRestore(File(made.path), null);
      expect(prepared, isA<Ok<BackupSummary>>());
      expect(
        (prepared as Ok<BackupSummary>).value.schemaVersion,
        AppDatabase.currentSchemaVersion,
      );
    });

    test('a locked backup without its password asks for it', () async {
      final made =
          ((await service().createBackup(_password)) as Ok<CreatedBackup>)
              .value;
      final result = await service().prepareRestore(File(made.path), null);
      expect(
        (result as Err<BackupSummary>).failure.message,
        contains('password'),
      );
      expect(paths.staged.existsSync(), isFalse);
    });
  });

  group('making a backup', () {
    test('writes a named file and remembers it', () async {
      final result = await service().createBackup(_password);
      final made = (result as Ok<CreatedBackup>).value;
      expect(File(made.path).existsSync(), isTrue);
      final local = clock.toLocal();
      String two(int n) => n.toString().padLeft(2, '0');
      expect(
        made.path,
        endsWith(
          'Finance Planner backup ${local.year}-${two(local.month)}-'
          '${two(local.day)} ${two(local.hour)}${two(local.minute)}.fpbk',
        ),
      );
      expect(made.fileCount, 1);
      expect(made.sizeBytes, File(made.path).lengthSync());
      expect(made.createdAtUtcMillis, clock.millisecondsSinceEpoch);
      expect(Directory('${paths.workRoot.path}/tmp').existsSync(), isFalse);

      final status = await service().status();
      expect(status.lastBackup!.sizeBytes, made.sizeBytes);
    });

    test('the next backup replaces the previous file', () async {
      final first =
          ((await service().createBackup(_password)) as Ok<CreatedBackup>)
              .value;
      clock = clock.add(const Duration(hours: 2));
      final second =
          ((await service().createBackup(_password)) as Ok<CreatedBackup>)
              .value;
      expect(File(first.path).existsSync(), isFalse);
      expect(File(second.path).existsSync(), isTrue);
    });

    test('a failure is reported plainly and logged as failed', () async {
      Future<R> failing<R>(FutureOr<R> Function() _) async =>
          throw StateError('disk full $_password');
      final result = await service(runner: failing).createBackup(_password);
      final failure = (result as Err<CreatedBackup>).failure;
      expect(failure, isA<StorageFailure>());
      expect(failure.message, isNot(contains(_password)));
      expect(Directory('${paths.workRoot.path}/out').listSync(), isEmpty);

      final status = await service().status();
      expect(status.lastBackup, isNull);
      final rows = await db.select(db.backupHistory).get();
      expect(rows.single.status, 'failed');
    });
  });

  group('restoring', () {
    Future<File> makeBackup() async {
      final made =
          ((await service().createBackup(_password)) as Ok<CreatedBackup>)
              .value;
      final copy = File('${dir.path}/kept.fpbk');
      File(made.path).copySync(copy.path);
      return copy;
    }

    test('the wrong password is explained and nothing is prepared', () async {
      final file = await makeBackup();
      final result = await service().prepareRestore(file, 'nope');
      final failure = (result as Err<BackupSummary>).failure;
      expect(failure, isA<ValidationFailure>());
      expect(failure.message, contains('password'));
      final status = await service().status();
      expect(status.restorePending, isFalse);
      expect(paths.staged.existsSync(), isFalse);
    });

    test('a file that is not a backup is refused', () async {
      final file = File('${dir.path}/notes.txt')..writeAsStringSync('hello');
      final result = await service().prepareRestore(file, _password);
      expect(result, isA<Err<BackupSummary>>());
    });

    test('preparing changes nothing until it is scheduled', () async {
      final file = await makeBackup();
      await setPref(db, 'greeting', '"changed"');
      final summary =
          ((await service().prepareRestore(file, _password))
                  as Ok<BackupSummary>)
              .value;
      expect(summary.fileCount, 1);
      expect(summary.createdAtUtcMillis, clock.millisecondsSinceEpoch);
      expect(await pref(db, 'greeting'), '"changed"');
      expect((await service().status()).restorePending, isFalse);

      await service().scheduleRestore();
      expect((await service().status()).restorePending, isTrue);
      await service().cancelRestore();
      expect((await service().status()).restorePending, isFalse);
      expect(paths.staged.existsSync(), isFalse);
    });

    test('restore on next start, then undo', () async {
      final file = await makeBackup();
      await setPref(db, 'greeting', '"changed"');
      expect(
        await service().prepareRestore(file, _password),
        isA<Ok<BackupSummary>>(),
      );
      await service().scheduleRestore();
      await db.close();

      // The next start.
      final outcome = await applyPendingRestore(paths);
      expect(outcome!.status, RestoreStatus.applied);

      db = AppDatabase(NativeDatabase(paths.database));
      expect(await pref(db, 'greeting'), '"hello"');
      var status = await service().status();
      expect(status.restorePending, isFalse);
      expect(status.hasSafetyCopy, isTrue);
      expect(status.lastRestore!.status, RestoreStatus.applied);

      expect(await service().scheduleUndo(), isA<Ok<void>>());
      status = await service().status();
      expect(status.restorePending, isTrue);
      await db.close();
      await applyPendingRestore(paths);

      db = AppDatabase(NativeDatabase(paths.database));
      expect(await pref(db, 'greeting'), '"changed"');
    });

    test('undo with nothing to go back to says so', () async {
      final result = await service().scheduleUndo();
      expect((result as Err<void>).failure, isA<NotFoundFailure>());
    });
  });

  group('choosing a password', () {
    test('needs at least 8 characters', () {
      expect(validateBackupPassword('short'), isNotNull);
      expect(validateBackupPassword('1234567'), isNotNull);
      expect(validateBackupPassword('12345678'), isNull);
    });
  });
}
