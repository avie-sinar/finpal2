import 'dart:convert';
import 'dart:io';

import 'package:finance_planner/features/backup/data/restore_swap.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory dir;
  late BackupPaths paths;
  final fixedNow = DateTime.utc(2026, 12, 22, 6);

  File live(String suffix) => File('${paths.database.path}$suffix');
  File liveFile(String name) => File(p.join(paths.filesRoot.path, name));

  void putLive(String label, {bool wal = false}) {
    paths.database.parent.createSync(recursive: true);
    paths.database.writeAsStringSync('db $label');
    if (wal) live('-wal').writeAsStringSync('wal $label');
    liveFile('files/doc.txt')
      ..createSync(recursive: true)
      ..writeAsStringSync('file $label');
  }

  void putSource(Directory source, String label) {
    File(p.join(source.path, 'database.sqlite'))
      ..createSync(recursive: true)
      ..writeAsStringSync('db $label');
    File(p.join(source.path, 'store', 'files', 'doc.txt'))
      ..createSync(recursive: true)
      ..writeAsStringSync('file $label');
  }

  String liveDb() => paths.database.readAsStringSync();
  String liveDoc() => liveFile('files/doc.txt').readAsStringSync();

  Future<RestoreOutcome?> apply({Future<void> Function(String)? onStep}) =>
      applyPendingRestore(paths, now: () => fixedNow, onStep: onStep);

  void writeMarker(String source, String phase) {
    paths.workRoot.createSync(recursive: true);
    paths.marker.writeAsStringSync(
      jsonEncode({'source': source, 'phase': phase}),
    );
  }

  setUp(() {
    dir = Directory.systemTemp.createTempSync('restore_swap_test');
    paths = BackupPaths(
      database: File('${dir.path}/live/app.sqlite'),
      filesRoot: Directory('${dir.path}/live/store'),
      workRoot: Directory('${dir.path}/work'),
    );
  });

  tearDown(() => dir.deleteSync(recursive: true));

  test('does nothing when nothing was asked for', () async {
    putLive('A');
    expect(await apply(), isNull);
    expect(liveDb(), 'db A');
    expect(await hasPendingRestore(paths), isFalse);
  });

  group('a restore that was asked for', () {
    test('replaces the data and keeps the old data as a safety copy', () async {
      putLive('A', wal: true);
      putSource(paths.staged, 'B');
      await markRestorePending(paths, RestoreSource.staged);
      expect(await hasPendingRestore(paths), isTrue);

      final outcome = await apply();
      expect(outcome!.status, RestoreStatus.applied);
      expect(outcome.atUtcMillis, fixedNow.millisecondsSinceEpoch);
      expect(liveDb(), 'db B');
      expect(liveDoc(), 'file B');
      expect(live('-wal').existsSync(), isFalse);

      expect(await hasPendingRestore(paths), isFalse);
      expect(paths.staged.existsSync(), isFalse);
      expect(paths.previous.existsSync(), isFalse);
      expect(
        File('${paths.safety.path}/database.sqlite').readAsStringSync(),
        'db A',
      );
      expect(
        File('${paths.safety.path}/database.sqlite-wal').readAsStringSync(),
        'wal A',
      );
      expect(
        File('${paths.safety.path}/store/files/doc.txt').readAsStringSync(),
        'file A',
      );
      final last = await lastRestoreOutcome(paths);
      expect(last!.status, RestoreStatus.applied);
    });

    test('works on a phone with nothing stored yet', () async {
      putSource(paths.staged, 'B');
      await markRestorePending(paths, RestoreSource.staged);
      expect((await apply())!.status, RestoreStatus.applied);
      expect(liveDb(), 'db B');
      expect(await hasSafetyCopy(paths), isFalse);
    });

    test('the second restore replaces the first safety copy', () async {
      putLive('A');
      putSource(paths.staged, 'B');
      await markRestorePending(paths, RestoreSource.staged);
      await apply();
      putSource(paths.staged, 'C');
      await markRestorePending(paths, RestoreSource.staged);
      await apply();
      expect(liveDb(), 'db C');
      expect(
        File('${paths.safety.path}/database.sqlite').readAsStringSync(),
        'db B',
      );
    });

    test('undo brings back what was there before, and can be undone', () async {
      putLive('A');
      putSource(paths.staged, 'B');
      await markRestorePending(paths, RestoreSource.staged);
      await apply();

      await markRestorePending(paths, RestoreSource.safety);
      expect((await apply())!.status, RestoreStatus.applied);
      expect(liveDb(), 'db A');
      expect(liveDoc(), 'file A');
      // B is now the safety copy, so undo can be undone.
      expect(
        File('${paths.safety.path}/database.sqlite').readAsStringSync(),
        'db B',
      );
    });

    test(
      'a restore that is not there fails without touching anything',
      () async {
        putLive('A');
        await markRestorePending(paths, RestoreSource.staged);
        final outcome = await apply();
        expect(outcome!.status, RestoreStatus.failed);
        expect(liveDb(), 'db A');
        expect(liveDoc(), 'file A');
        expect(await hasPendingRestore(paths), isFalse);
      },
    );

    test('an unreadable marker fails and is cleared', () async {
      putLive('A');
      paths.workRoot.createSync(recursive: true);
      paths.marker.writeAsStringSync('not json');
      final outcome = await apply();
      expect(outcome!.status, RestoreStatus.failed);
      expect(liveDb(), 'db A');
      expect(await hasPendingRestore(paths), isFalse);
    });

    test('cancelling drops the prepared data', () async {
      putLive('A');
      putSource(paths.staged, 'B');
      await markRestorePending(paths, RestoreSource.staged);
      await cancelPendingRestore(paths);
      expect(await hasPendingRestore(paths), isFalse);
      expect(paths.staged.existsSync(), isFalse);
      expect(await apply(), isNull);
      expect(liveDb(), 'db A');
    });
  });

  group('when something goes wrong', () {
    Future<void> failAt(String step) async {
      putLive('A', wal: true);
      putSource(paths.staged, 'B');
      await markRestorePending(paths, RestoreSource.staged);
      final outcome = await apply(
        onStep: (s) async {
          if (s == step) throw const FileSystemException('disk error');
        },
      );
      expect(outcome!.status, RestoreStatus.rolledBack);
      // The old data is back, exactly as it was.
      expect(liveDb(), 'db A');
      expect(live('-wal').readAsStringSync(), 'wal A');
      expect(liveDoc(), 'file A');
      // The prepared restore is still there to try again.
      expect(
        File('${paths.staged.path}/database.sqlite').readAsStringSync(),
        'db B',
      );
      expect(
        File('${paths.staged.path}/store/files/doc.txt').readAsStringSync(),
        'file B',
      );
      expect(paths.previous.existsSync(), isFalse);
      expect(await hasPendingRestore(paths), isFalse);
      expect(await hasSafetyCopy(paths), isFalse);
    }

    test('before anything moved', () => failAt('move-current'));
    test('after the old data was put aside', () => failAt('install'));
    test('after the new data was installed', () => failAt('installed'));
  });

  group('after the app was stopped part-way', () {
    test('during the swap, the old data is put back', () async {
      // The old data is aside, the new data is live, the marker says so.
      putSource(paths.previous, 'A');
      putLive('B');
      File('${paths.staged.path}/note.txt')
        ..createSync(recursive: true)
        ..writeAsStringSync('x');
      writeMarker('staged', 'swapping');
      // previous holds the store under "store", as the swap writes it.
      final outcome = await apply();
      expect(outcome!.status, RestoreStatus.rolledBack);
      expect(liveDb(), 'db A');
      expect(liveDoc(), 'file A');
      expect(paths.previous.existsSync(), isFalse);
      // The new data was kept for another try.
      expect(
        File('${paths.staged.path}/database.sqlite').readAsStringSync(),
        'db B',
      );
    });

    test('after the swap, only the tidying is finished', () async {
      putLive('B');
      putSource(paths.previous, 'A');
      paths.staged.createSync(recursive: true);
      writeMarker('staged', 'installed');
      final outcome = await apply();
      expect(outcome!.status, RestoreStatus.applied);
      expect(liveDb(), 'db B');
      expect(
        File('${paths.safety.path}/database.sqlite').readAsStringSync(),
        'db A',
      );
      expect(paths.previous.existsSync(), isFalse);
      expect(paths.staged.existsSync(), isFalse);
      expect(await hasPendingRestore(paths), isFalse);
    });
  });

  test('last outcome is null before any restore', () async {
    expect(await lastRestoreOutcome(paths), isNull);
  });
}
