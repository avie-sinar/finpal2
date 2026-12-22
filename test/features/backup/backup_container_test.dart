import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:finance_planner/features/backup/data/backup_container.dart';
import 'package:finance_planner/features/backup/data/backup_crypto.dart';
import 'package:finance_planner/features/backup/data/backup_format.dart';
import 'package:finance_planner/features/backup/domain/backup_errors.dart';
import 'package:flutter_test/flutter_test.dart';

const _iterations = 1000;

Uint8List _bytes(int length, [int seed = 0]) => Uint8List.fromList(
    [for (var i = 0; i < length; i++) (i * 31 + seed) % 256]);

Future<void> _write(
  File out,
  Future<void> Function(ContainerWriter writer) body, {
  String password = 'secret',
  int chunkSize = 64,
}) async {
  final raf = await out.open(mode: FileMode.write);
  try {
    final sink = await EncryptingSink.open(
      raf,
      password: password,
      iterations: _iterations,
      chunkSize: chunkSize,
      random: Random(1),
    );
    final writer = ContainerWriter(sink);
    await body(writer);
    await writer.finish();
    await sink.close();
  } finally {
    await raf.close();
  }
}

Future<Map<String, Uint8List>> _readAll(File file, String password) async {
  final raf = await file.open();
  try {
    final source = await DecryptingSource.open(raf, password);
    final reader = ContainerReader(source);
    final entries = <String, Uint8List>{};
    for (var e = await reader.next(); e != null; e = await reader.next()) {
      entries[e.path] = await reader.readBytes(e, limit: 1 << 20);
    }
    await source.finish();
    return entries;
  } finally {
    await raf.close();
  }
}

void main() {
  late Directory dir;
  late File file;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('backup_container_test');
    file = File('${dir.path}/a.fpbk');
  });

  tearDown(() => dir.deleteSync(recursive: true));

  Future<void> writeSample() => _write(file, (w) async {
        await w.addBytes('one', _bytes(10));
        await w.addBytes('empty', Uint8List(0));
        await w.addBytes('exact', _bytes(64, 5));
        await w.addBytes('long', _bytes(1000, 9));
      });

  test('everything written comes back, across many chunks', () async {
    await writeSample();
    final back = await _readAll(file, 'secret');
    expect(back.keys, ['one', 'empty', 'exact', 'long']);
    expect(back['one'], _bytes(10));
    expect(back['empty'], isEmpty);
    expect(back['exact'], _bytes(64, 5));
    expect(back['long'], _bytes(1000, 9));
  });

  test('a file on disk is streamed in and comes back identical', () async {
    final source = File('${dir.path}/source.bin')
      ..writeAsBytesSync(_bytes(300000, 3));
    await _write(file, (w) => w.addFile('big', source), chunkSize: 4096);
    final raf = await file.open();
    final reader = ContainerReader(await DecryptingSource.open(raf, 'secret'));
    final entry = (await reader.next())!;
    expect(entry.size, 300000);
    final out = File('${dir.path}/out.bin');
    final target = await out.open(mode: FileMode.write);
    await reader.readInto(entry, target);
    await target.close();
    expect(await reader.next(), isNull);
    await raf.close();
    expect(out.readAsBytesSync(), _bytes(300000, 3));
  });

  test('the file is not readable without the password', () async {
    await writeSample();
    final text = String.fromCharCodes(file.readAsBytesSync());
    expect(text.contains('exact'), isFalse);
  });

  test('two backups of the same data differ', () async {
    await _write(file, (w) => w.addBytes('x', _bytes(100)));
    final second = File('${dir.path}/b.fpbk');
    // Random(1) is used for both on purpose here, so only a new random
    // source makes them differ.
    final raf = await second.open(mode: FileMode.write);
    final sink = await EncryptingSink.open(
      raf,
      password: 'secret',
      iterations: _iterations,
      chunkSize: 64,
    );
    final writer = ContainerWriter(sink);
    await writer.addBytes('x', _bytes(100));
    await writer.finish();
    await sink.close();
    await raf.close();
    expect(second.readAsBytesSync(), isNot(file.readAsBytesSync()));
  });

  group('refuses', () {
    test('the wrong password', () async {
      await writeSample();
      expect(
        () => _readAll(file, 'Secret'),
        throwsA(isA<BackupPasswordException>()),
      );
    });

    test('a changed header', () async {
      await writeSample();
      final bytes = file.readAsBytesSync();
      bytes[8] ^= 1; // the iteration count
      file.writeAsBytesSync(bytes);
      expect(() => _readAll(file, 'secret'), throwsA(isA<BackupException>()));
    });

    test('a changed byte in the middle of the data', () async {
      await writeSample();
      final bytes = file.readAsBytesSync();
      bytes[bytes.length - 30] ^= 0xFF;
      file.writeAsBytesSync(bytes);
      expect(
        () => _readAll(file, 'secret'),
        throwsA(isA<BackupFormatException>()),
      );
    });

    test('a file cut short', () async {
      await writeSample();
      final bytes = file.readAsBytesSync();
      file.writeAsBytesSync(bytes.sublist(0, bytes.length - 20));
      expect(
        () => _readAll(file, 'secret'),
        throwsA(isA<BackupFormatException>()),
      );
    });

    test('a file cut exactly after a whole chunk', () async {
      await writeSample();
      final bytes = file.readAsBytesSync();
      // Header, then the first chunk: 4 + 64 + 16 bytes.
      file.writeAsBytesSync(bytes.sublist(0, BackupHeader.length + 84));
      expect(
        () => _readAll(file, 'secret'),
        throwsA(isA<BackupFormatException>()),
      );
    });

    test('data added at the end', () async {
      await writeSample();
      file.writeAsBytesSync([...file.readAsBytesSync(), 1, 2, 3]);
      expect(
        () => _readAll(file, 'secret'),
        throwsA(isA<BackupFormatException>()),
      );
    });

    test('chunks in a different order', () async {
      await writeSample();
      final bytes = file.readAsBytesSync();
      const start = BackupHeader.length;
      const chunk = 84;
      final swapped = Uint8List.fromList([
        ...bytes.sublist(0, start),
        ...bytes.sublist(start + chunk, start + 2 * chunk),
        ...bytes.sublist(start, start + chunk),
        ...bytes.sublist(start + 2 * chunk),
      ]);
      file.writeAsBytesSync(swapped);
      expect(() => _readAll(file, 'secret'), throwsA(isA<BackupException>()));
    });

    test('a file that is not a backup', () async {
      file.writeAsStringSync('just some text, not a backup at all');
      expect(
        () => _readAll(file, 'secret'),
        throwsA(isA<BackupFormatException>()),
      );
    });

    test('an empty file', () async {
      file.writeAsBytesSync([]);
      expect(
        () => _readAll(file, 'secret'),
        throwsA(isA<BackupFormatException>()),
      );
    });
  });

  group('paths a backup may use', () {
    test('the manifest, the database and stored files only', () {
      for (final ok in [
        'manifest.json',
        'database.sqlite',
        'store/files/documents/a.jpg',
        'store/x',
      ]) {
        expect(isAllowedBackupPath(ok), isTrue, reason: ok);
      }
      for (final bad in [
        '',
        '/etc/passwd',
        '../evil',
        'store/../../evil',
        'store/./a',
        'store//a',
        'store',
        'store/',
        'other/file',
        'manifest.json/x',
        r'store\a',
        'store/C:/a',
        'store/a\u0000b',
        'database.sqlite/../x',
      ]) {
        expect(isAllowedBackupPath(bad), isFalse, reason: bad);
      }
      expect(isAllowedBackupPath('store/${'a' * 2000}'), isFalse);
    });
  });
}
