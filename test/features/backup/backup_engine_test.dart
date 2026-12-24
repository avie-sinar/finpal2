import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:drift/drift.dart'
    show InsertMode, Variable, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:finance_planner/core/database/app_database.dart';
import 'package:finance_planner/features/backup/data/backup_container.dart';
import 'package:finance_planner/features/backup/data/backup_crypto.dart';
import 'package:finance_planner/features/backup/data/backup_engine.dart';
import 'package:finance_planner/features/backup/data/backup_manifest.dart';
import 'package:finance_planner/features/backup/data/restore_swap.dart';
import 'package:finance_planner/features/backup/domain/backup_errors.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

const _iterations = 1000;
const _password = 'correct horse';

Uint8List _bytes(int length, int seed) =>
    Uint8List.fromList([for (var i = 0; i < length; i++) (i * 7 + seed) % 256]);

void main() {
  late Directory dir;
  late BackupPaths paths;
  late AppDatabase db;

  Future<void> setPref(AppDatabase database, String key, String value) =>
      database
          .into(database.applicationPreferences)
          .insert(
            ApplicationPreferencesCompanion.insert(key: key, valueJson: value),
            mode: InsertMode.insertOrReplace,
          );

  Future<String?> pref(AppDatabase database, String key) async {
    final rows = await database
        .customSelect(
          'SELECT value_json FROM application_preferences WHERE "key" = ?',
          variables: [Variable.withString(key)],
        )
        .get();
    return rows.isEmpty ? null : rows.single.read<String>('value_json');
  }

  void writeStore() {
    File('${paths.filesRoot.path}/files/documents/a.jpg')
      ..createSync(recursive: true)
      ..writeAsBytesSync(_bytes(5000, 1));
    File('${paths.filesRoot.path}/files/documents/sub/b.pdf')
      ..createSync(recursive: true)
      ..writeAsBytesSync(_bytes(70000, 2));
    File('${paths.filesRoot.path}/tmp/unsaved-scan.jpg')
      ..createSync(recursive: true)
      ..writeAsBytesSync(_bytes(100, 3));
  }

  Future<File> makeBackup({
    String password = _password,
    int? schemaVersion,
    String name = 'backup.fpbk',
  }) async {
    final snapshot = File('${dir.path}/snapshot.sqlite');
    await snapshotDatabase(db, snapshot);
    final output = File('${dir.path}/$name');
    await runBackup(
      BackupJob(
        databaseSnapshot: snapshot,
        filesRoot: paths.filesRoot,
        output: output,
        password: password,
        schemaVersion: schemaVersion ?? AppDatabase.currentSchemaVersion,
        createdAtUtcMillis: 1700000000000,
        kdfIterations: _iterations,
        chunkSize: 4096,
      ),
    );
    return output;
  }

  setUpAll(() {
    // These tests deliberately open several databases on different files.
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  });

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('backup_engine_test');
    paths = BackupPaths(
      database: File('${dir.path}/live/finance_planner.sqlite'),
      filesRoot: Directory('${dir.path}/live/finance_planner_files'),
      workRoot: Directory('${dir.path}/work'),
    );
    paths.database.parent.createSync(recursive: true);
    db = AppDatabase(NativeDatabase(paths.database));
    await setPref(db, 'greeting', '"hello"');
    writeStore();
  });

  tearDown(() async {
    await db.close();
    dir.deleteSync(recursive: true);
  });

  group('making a backup', () {
    test('contains the database and stored files, not unsaved scans', () async {
      final output = await makeBackup();
      final manifest = await verifyBackup(output, _password);
      expect(manifest.fileCount, 2);
      expect(manifest.schemaVersion, AppDatabase.currentSchemaVersion);
      expect(manifest.createdAtUtcMillis, 1700000000000);
      expect(manifest.totalBytes, greaterThan(75000));
      expect(File('${output.path}.partial').existsSync(), isFalse);
    });

    test('the live database keeps working while it is copied', () async {
      await makeBackup();
      await setPref(db, 'after', '"still works"');
      expect(await pref(db, 'after'), '"still works"');
    });

    test('a failed backup leaves no file behind', () async {
      final output = File('${dir.path}/never.fpbk');
      await expectLater(
        runBackup(
          BackupJob(
            databaseSnapshot: File('${dir.path}/missing.sqlite'),
            filesRoot: paths.filesRoot,
            output: output,
            password: _password,
            schemaVersion: 1,
            createdAtUtcMillis: 0,
            kdfIterations: _iterations,
          ),
        ),
        throwsA(isA<Object>()),
      );
      expect(output.existsSync(), isFalse);
      expect(File('${output.path}.partial').existsSync(), isFalse);
    });

    test('works with no stored files at all', () async {
      paths.filesRoot.deleteSync(recursive: true);
      final output = await makeBackup();
      final manifest = await verifyBackup(output, _password);
      expect(manifest.fileCount, 0);
    });

    test('verifying with the wrong password fails', () async {
      final output = await makeBackup();
      expect(
        () => verifyBackup(output, 'nope'),
        throwsA(isA<BackupPasswordException>()),
      );
    });
  });

  group('preparing a restore', () {
    test('brings back the database and every stored file', () async {
      final output = await makeBackup();
      final manifest = await stageBackup(
        backup: output,
        password: _password,
        paths: paths,
      );
      expect(manifest.fileCount, 2);

      final restored = AppDatabase(
        NativeDatabase(File('${paths.staged.path}/database.sqlite')),
      );
      expect(await pref(restored, 'greeting'), '"hello"');
      await restored.close();

      File staged(String relative) =>
          File('${paths.staged.path}/store/$relative');
      expect(
        staged('files/documents/a.jpg').readAsBytesSync(),
        _bytes(5000, 1),
      );
      expect(
        staged('files/documents/sub/b.pdf').readAsBytesSync(),
        _bytes(70000, 2),
      );
      expect(staged('tmp/unsaved-scan.jpg').existsSync(), isFalse);
      // Nothing live was touched.
      expect(await pref(db, 'greeting'), '"hello"');
    });

    test('the wrong password leaves nothing staged', () async {
      final output = await makeBackup();
      await expectLater(
        stageBackup(backup: output, password: 'wrong', paths: paths),
        throwsA(isA<BackupPasswordException>()),
      );
      expect(paths.staged.existsSync(), isFalse);
    });

    test('a backup from a newer version of the app is refused', () async {
      final output = await makeBackup(
        schemaVersion: AppDatabase.currentSchemaVersion + 1,
      );
      await expectLater(
        stageBackup(backup: output, password: _password, paths: paths),
        throwsA(isA<BackupTooNewException>()),
      );
      expect(paths.staged.existsSync(), isFalse);
    });

    test('a database that cannot be read is refused', () async {
      final output = File('${dir.path}/junk.fpbk');
      final raf = await output.open(mode: FileMode.write);
      final sink = await EncryptingSink.open(
        raf,
        password: _password,
        iterations: _iterations,
        chunkSize: 4096,
        random: Random(2),
      );
      final writer = ContainerWriter(sink);
      await writer.addBytes(
        'manifest.json',
        const BackupManifest(
          schemaVersion: 1,
          createdAtUtcMillis: 0,
          fileCount: 0,
          totalBytes: 100,
        ).toBytes(),
      );
      await writer.addBytes('database.sqlite', _bytes(5000, 4));
      await writer.finish();
      await sink.close();
      await raf.close();

      await expectLater(
        stageBackup(backup: output, password: _password, paths: paths),
        throwsA(isA<BackupFormatException>()),
      );
      expect(paths.staged.existsSync(), isFalse);
    });

    test('a backup without a database is refused', () async {
      final output = File('${dir.path}/nodb.fpbk');
      final raf = await output.open(mode: FileMode.write);
      final sink = await EncryptingSink.open(
        raf,
        password: _password,
        iterations: _iterations,
        random: Random(3),
      );
      final writer = ContainerWriter(sink);
      await writer.addBytes(
        'manifest.json',
        const BackupManifest(
          schemaVersion: 1,
          createdAtUtcMillis: 0,
          fileCount: 0,
          totalBytes: 0,
        ).toBytes(),
      );
      await writer.finish();
      await sink.close();
      await raf.close();
      await expectLater(
        stageBackup(backup: output, password: _password, paths: paths),
        throwsA(isA<BackupFormatException>()),
      );
    });

    test('an entry that tries to leave the folder is refused', () async {
      final output = File('${dir.path}/evil.fpbk');
      final raf = await output.open(mode: FileMode.write);
      final sink = await EncryptingSink.open(
        raf,
        password: _password,
        iterations: _iterations,
        random: Random(4),
      );
      final writer = ContainerWriter(sink);
      await writer.addBytes(
        'manifest.json',
        const BackupManifest(
          schemaVersion: 1,
          createdAtUtcMillis: 0,
          fileCount: 0,
          totalBytes: 0,
        ).toBytes(),
      );
      await writer.addBytes('store/../../escaped.txt', _bytes(10, 1));
      await writer.finish();
      await sink.close();
      await raf.close();
      await expectLater(
        stageBackup(backup: output, password: _password, paths: paths),
        throwsA(isA<BackupFormatException>()),
      );
      expect(File('${dir.path}/escaped.txt').existsSync(), isFalse);
      expect(
        File(p.join(dir.path, 'work', 'escaped.txt')).existsSync(),
        isFalse,
      );
    });

    test('staging again replaces what was staged before', () async {
      final output = await makeBackup();
      await stageBackup(backup: output, password: _password, paths: paths);
      File('${paths.staged.path}/leftover.txt').writeAsStringSync('old');
      await stageBackup(backup: output, password: _password, paths: paths);
      expect(File('${paths.staged.path}/leftover.txt').existsSync(), isFalse);
    });
  });

  group('whole cycle', () {
    test('back up, change things, restore, and get the backup back', () async {
      final output = await makeBackup();

      // Changes made after the backup.
      await setPref(db, 'greeting', '"changed"');
      await setPref(db, 'extra', '"added later"');
      File(
        '${paths.filesRoot.path}/files/documents/a.jpg',
      ).writeAsBytesSync(_bytes(10, 9));
      File(
        '${paths.filesRoot.path}/files/documents/new.jpg',
      ).writeAsBytesSync(_bytes(10, 8));

      await stageBackup(backup: output, password: _password, paths: paths);
      await markRestorePending(paths, RestoreSource.staged);
      await db.close();

      final outcome = await applyPendingRestore(paths);
      expect(outcome!.status, RestoreStatus.applied);

      final restored = AppDatabase(NativeDatabase(paths.database));
      expect(await pref(restored, 'greeting'), '"hello"');
      expect(await pref(restored, 'extra'), isNull);
      await restored.close();
      expect(
        File('${paths.filesRoot.path}/files/documents/a.jpg').readAsBytesSync(),
        _bytes(5000, 1),
      );
      expect(
        File('${paths.filesRoot.path}/files/documents/new.jpg').existsSync(),
        isFalse,
      );

      // The data from before the restore is kept, and can be brought back.
      expect(await hasSafetyCopy(paths), isTrue);
      await markRestorePending(paths, RestoreSource.safety);
      final undo = await applyPendingRestore(paths);
      expect(undo!.status, RestoreStatus.applied);
      final undone = AppDatabase(NativeDatabase(paths.database));
      expect(await pref(undone, 'greeting'), '"changed"');
      expect(await pref(undone, 'extra'), '"added later"');
      await undone.close();
      expect(
        File('${paths.filesRoot.path}/files/documents/new.jpg').existsSync(),
        isTrue,
      );

      // db is closed already; give tearDown something harmless to close.
      db = AppDatabase(NativeDatabase.memory());
    });
  });
}
