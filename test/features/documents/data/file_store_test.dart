import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:finance_planner/features/documents/data/file_store.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory dir;
  late FileStore store;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('file_store_test');
    store = FileStore(dir, now: () => DateTime.utc(2026, 12, 18));
  });

  tearDown(() => dir.deleteSync(recursive: true));

  List<int> bytes(String text) => utf8.encode(text);

  test('stage hashes the content and plans a relative path', () async {
    final staged = await store.stageBytes(
      bytes('hello'),
      mimeType: 'image/jpeg',
    );
    expect(staged.sha256, sha256.convert(bytes('hello')).toString());
    expect(staged.sizeBytes, 5);
    expect(staged.relativePath, startsWith('files/2026/12/'));
    expect(staged.relativePath, endsWith('.jpg'));
    expect(staged.relativePath, isNot(contains(dir.path)));
    expect(File(staged.tempPath).existsSync(), isTrue);
  });

  test('stage copies a source file and leaves the original alone', () async {
    final source = File('${dir.path}/source.pdf')
      ..writeAsBytesSync(bytes('pdf'));
    final staged = await store.stage(source, mimeType: 'application/pdf');
    expect(source.existsSync(), isTrue);
    expect(staged.relativePath, endsWith('.pdf'));
    expect(File(staged.tempPath).readAsBytesSync(), bytes('pdf'));
  });

  test(
    'commit moves the file into place and removes the staged copy',
    () async {
      final staged = await store.stageBytes(bytes('x'), mimeType: 'image/png');
      await store.commit(staged);
      expect(File(staged.tempPath).existsSync(), isFalse);
      expect(store.resolve(staged.relativePath).readAsBytesSync(), bytes('x'));
    },
  );

  test('commit fails when the staged file is gone', () async {
    final staged = await store.stageBytes(bytes('x'), mimeType: 'image/png');
    File(staged.tempPath).deleteSync();
    await expectLater(
      store.commit(staged),
      throwsA(isA<FileSystemException>()),
    );
  });

  test('discard removes a staged file', () async {
    final staged = await store.stageBytes(bytes('x'), mimeType: 'image/png');
    await store.discard(staged);
    expect(File(staged.tempPath).existsSync(), isFalse);
  });

  group('resolve', () {
    for (final bad in [
      '',
      '/etc/passwd',
      '../outside.jpg',
      'files/../../outside.jpg',
      'files//x.jpg',
      r'files\x.jpg',
    ]) {
      test('rejects "$bad"', () {
        expect(() => store.resolve(bad), throwsArgumentError);
      });
    }

    test('accepts a normal relative path', () {
      expect(store.resolve('files/2026/12/a.jpg').path, startsWith(dir.path));
    });
  });

  group('reconcile', () {
    test(
      'removes stale staging and orphan files, reports missing ones',
      () async {
        final kept = await store.stageBytes(bytes('k'), mimeType: 'image/png');
        await store.commit(kept);
        final orphan = await store.stageBytes(
          bytes('o'),
          mimeType: 'image/png',
        );
        await store.commit(orphan);
        final stale = await store.stageBytes(bytes('s'), mimeType: 'image/png');

        final report = await store.reconcile({
          kept.relativePath,
          'files/2026/12/gone.jpg',
        }, grace: Duration.zero);

        expect(report.removedOrphans, 1);
        expect(report.removedTemp, 1);
        expect(report.missing, ['files/2026/12/gone.jpg']);
        expect(store.resolve(kept.relativePath).existsSync(), isTrue);
        expect(store.resolve(orphan.relativePath).existsSync(), isFalse);
        expect(File(stale.tempPath).existsSync(), isFalse);
      },
    );

    test('leaves recent files alone during the grace period', () async {
      final fresh = await store.stageBytes(bytes('f'), mimeType: 'image/png');
      await store.commit(fresh);
      final pending = await store.stageBytes(bytes('p'), mimeType: 'image/png');

      final report = await store.reconcile(const {});

      expect(report.removedOrphans, 0);
      expect(report.removedTemp, 0);
      expect(store.resolve(fresh.relativePath).existsSync(), isTrue);
      expect(File(pending.tempPath).existsSync(), isTrue);
    });

    test('works before anything was ever stored', () async {
      final report = await store.reconcile(const {'files/x.jpg'});
      expect(report.missing, ['files/x.jpg']);
    });
  });

  group('combinedContentHash', () {
    test('is the file hash for a single page', () {
      expect(combinedContentHash(['abc']), 'abc');
    });

    test('depends on page order for several pages', () {
      expect(
        combinedContentHash(['a', 'b']),
        isNot(combinedContentHash(['b', 'a'])),
      );
      expect(
        combinedContentHash(['a', 'b']),
        sha256.convert(utf8.encode('a,b')).toString(),
      );
    });
  });

  test('extensionForMime maps known types and falls back to bin', () {
    expect(extensionForMime('image/jpeg'), 'jpg');
    expect(extensionForMime('IMAGE/PNG'), 'png');
    expect(extensionForMime('application/pdf'), 'pdf');
    expect(extensionForMime('text/plain'), 'bin');
  });
}
