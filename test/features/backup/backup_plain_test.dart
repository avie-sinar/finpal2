import 'dart:io';
import 'dart:typed_data';

import 'package:finance_planner/features/backup/data/backup_container.dart';
import 'package:finance_planner/features/backup/data/backup_plain.dart';
import 'package:finance_planner/features/backup/domain/backup_errors.dart';
import 'package:flutter_test/flutter_test.dart';

Uint8List _bytes(int length) =>
    Uint8List.fromList([for (var i = 0; i < length; i++) (i * 13) % 256]);

Future<void> _write(File out) async {
  final raf = await out.open(mode: FileMode.write);
  try {
    final sink = await PlainSink.open(raf);
    final writer = ContainerWriter(sink);
    await writer.addBytes('manifest.json', _bytes(50));
    await writer.addBytes('database.sqlite', _bytes(9000));
    await writer.finish();
    await sink.close();
  } finally {
    await raf.close();
  }
}

Future<Map<String, Uint8List>> _read(File file) async {
  final raf = await file.open();
  try {
    final source = await PlainSource.open(raf);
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
    dir = Directory.systemTemp.createTempSync('plain_test');
    file = File('${dir.path}/b.fpbk');
  });
  tearDown(() => dir.deleteSync(recursive: true));

  test('round trip', () async {
    await _write(file);
    final entries = await _read(file);
    expect(entries['database.sqlite'], _bytes(9000));
    expect(entries['manifest.json'], _bytes(50));
  });

  test('a changed byte is caught', () async {
    await _write(file);
    final bytes = file.readAsBytesSync();
    bytes[2000] ^= 1;
    file.writeAsBytesSync(bytes);
    expect(_read(file), throwsA(isA<BackupFormatException>()));
  });

  test('a cut-short file is caught', () async {
    await _write(file);
    final bytes = file.readAsBytesSync();
    file.writeAsBytesSync(bytes.sublist(0, bytes.length - 40));
    expect(_read(file), throwsA(isA<BackupFormatException>()));
  });

  test('extra data at the end is caught', () async {
    await _write(file);
    file.writeAsBytesSync([...file.readAsBytesSync(), 1, 2, 3]);
    expect(_read(file), throwsA(isA<BackupFormatException>()));
  });

  test('another kind of file is not a backup', () async {
    file.writeAsBytesSync(_bytes(200));
    expect(_read(file), throwsA(isA<BackupFormatException>()));
  });
}
