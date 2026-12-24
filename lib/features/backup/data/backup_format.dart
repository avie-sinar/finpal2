import 'dart:typed_data';

import 'package:finance_planner/features/backup/domain/backup_errors.dart';

/// The backup file starts with these four bytes ("FPBK").
const List<int> backupMagic = [0x46, 0x50, 0x42, 0x4B];

const int backupFormatVersion = 1;

/// Key stretching strength for new backups. Stored in the file, so it can be
/// raised later without breaking old backups.
const int defaultKdfIterations = 300000;

/// Plain bytes per encrypted chunk.
const int defaultChunkSize = 1 << 20;

const int _maxKdfIterations = 10000000;
const int _minChunkSize = 16;
const int _maxChunkSize = 16 << 20;

/// What the file says about how to read the rest of it.
///
/// Layout (41 bytes): magic(4) version(1) iterations(4) salt(16)
/// baseNonce(12) chunkSize(4), big-endian. The whole header is also fed to
/// every chunk's authentication, so changing it makes decryption fail.
class BackupHeader {
  BackupHeader({
    required this.iterations,
    required this.salt,
    required this.baseNonce,
    required this.chunkSize,
  });

  static const int length = 41;

  final int iterations;
  final Uint8List salt;
  final Uint8List baseNonce;
  final int chunkSize;

  Uint8List encode() {
    final bytes = Uint8List(length);
    final view = ByteData.sublistView(bytes);
    bytes.setRange(0, 4, backupMagic);
    bytes[4] = backupFormatVersion;
    view.setUint32(5, iterations);
    bytes.setRange(9, 25, salt);
    bytes.setRange(25, 37, baseNonce);
    view.setUint32(37, chunkSize);
    return bytes;
  }

  static BackupHeader decode(Uint8List bytes) {
    if (bytes.length < length) {
      throw const BackupFormatException('This is not a backup file.');
    }
    for (var i = 0; i < backupMagic.length; i++) {
      if (bytes[i] != backupMagic[i]) {
        throw const BackupFormatException('This is not a backup file.');
      }
    }
    if (bytes[4] > backupFormatVersion) throw const BackupTooNewException();
    if (bytes[4] != backupFormatVersion) {
      throw const BackupFormatException('This backup format is not supported.');
    }
    final view = ByteData.sublistView(bytes);
    final iterations = view.getUint32(5);
    final chunkSize = view.getUint32(37);
    if (iterations < 1 ||
        iterations > _maxKdfIterations ||
        chunkSize < _minChunkSize ||
        chunkSize > _maxChunkSize) {
      throw const BackupFormatException('The backup file is damaged.');
    }
    return BackupHeader(
      iterations: iterations,
      salt: Uint8List.fromList(bytes.sublist(9, 25)),
      baseNonce: Uint8List.fromList(bytes.sublist(25, 37)),
      chunkSize: chunkSize,
    );
  }
}
