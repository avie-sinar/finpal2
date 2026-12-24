import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:finance_planner/features/backup/domain/backup_errors.dart';

/// Where container bytes go.
abstract interface class ByteSink {
  Future<void> add(Uint8List data);
}

/// Where container bytes come from; [read] returns exactly [n] bytes or
/// throws.
abstract interface class ByteSource {
  Future<Uint8List> read(int n);
}

/// A [ByteSource] that can check, at the end, that the whole file was sound
/// and nothing follows the data.
abstract interface class VerifiedSource implements ByteSource {
  Future<void> finish();
}

const int _maxPathBytes = 1024;
const int _blockSize = 256 * 1024;

/// No single file in a backup is larger than this.
const int maxEntryBytes = 16 << 30;

/// The only places a backup may write to: its manifest, its settings, the
/// database, and the stored files. Everything else, and any path that could climb out of
/// the target folder, is refused.
bool isAllowedBackupPath(String path) {
  if (path.isEmpty ||
      utf8.encode(path).length > _maxPathBytes ||
      path.contains('\\') ||
      path.contains('\u0000') ||
      path.startsWith('/')) {
    return false;
  }
  final segments = path.split('/');
  for (final s in segments) {
    if (s.isEmpty || s == '.' || s == '..' || s.contains(':')) return false;
  }
  return path == 'manifest.json' ||
      path == 'preferences.json' ||
      path == 'database.sqlite' ||
      (segments.first == 'store' && segments.length > 1);
}

/// Writes files one after another:
/// `01 | pathLength(2) | path | size(8) | bytes`, then `00` at the end.
class ContainerWriter {
  ContainerWriter(this._sink);

  final ByteSink _sink;

  Future<void> _header(String path, int size) async {
    final pathBytes = utf8.encode(path);
    final head = ByteData(1 + 2 + pathBytes.length + 8);
    head.setUint8(0, 1);
    head.setUint16(1, pathBytes.length);
    final bytes = head.buffer.asUint8List()
      ..setRange(3, 3 + pathBytes.length, pathBytes);
    head.setUint64(3 + pathBytes.length, size);
    await _sink.add(bytes);
  }

  Future<void> addBytes(String path, Uint8List data) async {
    await _header(path, data.length);
    await _sink.add(data);
  }

  Future<void> addFile(String path, File file) async {
    final input = await file.open();
    try {
      final size = await input.length();
      await _header(path, size);
      var remaining = size;
      while (remaining > 0) {
        final block = await input.read(min(remaining, _blockSize));
        if (block.isEmpty) {
          throw FileSystemException('A file changed while it was read');
        }
        await _sink.add(block);
        remaining -= block.length;
      }
    } finally {
      await input.close();
    }
  }

  Future<void> finish() => _sink.add(Uint8List.fromList([0]));
}

class ContainerEntry {
  const ContainerEntry(this.path, this.size);

  final String path;
  final int size;
}

/// Reads what [ContainerWriter] wrote. Each entry must be read (or skipped)
/// before asking for the next.
class ContainerReader {
  ContainerReader(this._source);

  final ByteSource _source;
  int _remaining = 0;

  /// The next entry, or null at the end marker.
  Future<ContainerEntry?> next() async {
    await _skipRemaining();
    final kind = (await _source.read(1))[0];
    if (kind == 0) return null;
    if (kind != 1) {
      throw const BackupFormatException('The backup file is damaged.');
    }
    final pathLength = ByteData.sublistView(await _source.read(2)).getUint16(0);
    if (pathLength == 0 || pathLength > _maxPathBytes) {
      throw const BackupFormatException('The backup file is damaged.');
    }
    final String path;
    try {
      path = utf8.decode(await _source.read(pathLength));
    } on FormatException {
      throw const BackupFormatException('The backup file is damaged.');
    }
    final size = ByteData.sublistView(await _source.read(8)).getUint64(0);
    if (size < 0 || size > maxEntryBytes) {
      throw const BackupFormatException('The backup file is damaged.');
    }
    _remaining = size;
    return ContainerEntry(path, size);
  }

  /// All of a small entry in memory; refuses anything over [limit].
  Future<Uint8List> readBytes(
    ContainerEntry entry, {
    int limit = 1 << 20,
  }) async {
    if (entry.size > limit) {
      throw const BackupFormatException('The backup file is damaged.');
    }
    _remaining = 0;
    return _source.read(entry.size);
  }

  /// Copies an entry into [out].
  Future<void> readInto(ContainerEntry entry, RandomAccessFile out) async {
    while (_remaining > 0) {
      final block = await _source.read(min(_remaining, _blockSize));
      await out.writeFrom(block);
      _remaining -= block.length;
    }
  }

  Future<void> _skipRemaining() async {
    while (_remaining > 0) {
      final block = await _source.read(min(_remaining, _blockSize));
      _remaining -= block.length;
    }
  }
}
