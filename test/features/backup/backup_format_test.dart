import 'dart:typed_data';

import 'package:finance_planner/features/backup/data/backup_crypto.dart';
import 'package:finance_planner/features/backup/data/backup_format.dart';
import 'package:finance_planner/features/backup/domain/backup_errors.dart';
import 'package:flutter_test/flutter_test.dart';

BackupHeader _header({int iterations = 1000, int chunkSize = 64}) =>
    BackupHeader(
      iterations: iterations,
      salt: Uint8List.fromList(List.generate(16, (i) => i)),
      baseNonce: Uint8List.fromList(List.generate(12, (i) => 100 + i)),
      chunkSize: chunkSize,
    );

void main() {
  group('header', () {
    test('is 41 bytes and reads back what was written', () {
      final bytes = _header().encode();
      expect(bytes, hasLength(BackupHeader.length));
      expect(bytes.sublist(0, 4), backupMagic);
      final back = BackupHeader.decode(bytes);
      expect(back.iterations, 1000);
      expect(back.chunkSize, 64);
      expect(back.salt, List.generate(16, (i) => i));
      expect(back.baseNonce, List.generate(12, (i) => 100 + i));
    });

    test('a file that is not a backup is refused', () {
      final bytes = _header().encode()..[0] = 0x00;
      expect(
        () => BackupHeader.decode(bytes),
        throwsA(isA<BackupFormatException>()),
      );
      expect(
        () => BackupHeader.decode(Uint8List(10)),
        throwsA(isA<BackupFormatException>()),
      );
    });

    test('a newer format asks for an app update', () {
      final bytes = _header().encode()..[4] = backupFormatVersion + 1;
      expect(
        () => BackupHeader.decode(bytes),
        throwsA(isA<BackupTooNewException>()),
      );
    });

    test('an older, unknown format is refused', () {
      final bytes = _header().encode()..[4] = 0;
      expect(
        () => BackupHeader.decode(bytes),
        throwsA(isA<BackupFormatException>()),
      );
    });

    test('absurd settings are refused', () {
      for (final bad in [
        _header(iterations: 0),
        _header(iterations: 50000000),
        _header(chunkSize: 4),
        _header(chunkSize: 1 << 30),
      ]) {
        expect(
          () => BackupHeader.decode(bad.encode()),
          throwsA(isA<BackupFormatException>()),
        );
      }
    });
  });

  group('chunk nonces and authenticated data', () {
    test('every chunk gets its own nonce and the base is untouched', () {
      final base = _header().baseNonce;
      final copy = Uint8List.fromList(base);
      final seen = <String>{};
      for (var i = 0; i < 1000; i++) {
        expect(seen.add(chunkNonce(base, i).join(',')), isTrue);
      }
      expect(base, copy);
      expect(chunkNonce(base, 0), base);
    });

    test('position and finality are part of what is authenticated', () {
      final header = _header().encode();
      final a = chunkAad(header, 0, isFinal: false);
      expect(chunkAad(header, 1, isFinal: false), isNot(a));
      expect(chunkAad(header, 0, isFinal: true), isNot(a));
      expect(chunkAad(header, 0, isFinal: false), a);
      final other = _header(iterations: 1001).encode();
      expect(chunkAad(other, 0, isFinal: false), isNot(a));
    });
  });
}
