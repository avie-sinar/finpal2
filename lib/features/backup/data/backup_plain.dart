import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:finance_planner/features/backup/data/backup_container.dart';
import 'package:finance_planner/features/backup/domain/backup_errors.dart';

/// First bytes of a backup that is not password-locked ("FPBP").
const List<int> plainMagic = [0x46, 0x50, 0x42, 0x50];
const int plainFormatVersion = 1;
const int _headerLength = 5;
const int _digestLength = 32;

class _Capture implements Sink<Digest> {
  Digest? value;

  @override
  void add(Digest data) => value = data;

  @override
  void close() {}
}

/// Writes a backup without a password: `FPBP`, a version byte, the data, and
/// a SHA-256 of all of it. The hash catches a cut-short or damaged file; it
/// is not a lock, so such a file is only as private as where it is kept (the
/// app's hidden Google Drive folder).
class PlainSink implements ByteSink {
  PlainSink._(this._out, this._capture, this._hash);

  static Future<PlainSink> open(RandomAccessFile out) async {
    final capture = _Capture();
    final hash = sha256.startChunkedConversion(capture);
    final sink = PlainSink._(out, capture, hash);
    await sink.add(Uint8List.fromList([...plainMagic, plainFormatVersion]));
    return sink;
  }

  final RandomAccessFile _out;
  final _Capture _capture;
  final ByteConversionSink _hash;

  @override
  Future<void> add(Uint8List data) async {
    _hash.add(data);
    await _out.writeFrom(data);
  }

  /// Writes the closing hash and flushes. Always call this; without it the
  /// file is rejected as cut short.
  Future<void> close() async {
    _hash.close();
    await _out.writeFrom(_capture.value!.bytes);
    await _out.flush();
  }
}

/// Reads a backup written by [PlainSink], and checks its hash at the end.
class PlainSource implements VerifiedSource {
  PlainSource._(this._in, this._dataEnd, this._capture, this._hash);

  static Future<PlainSource> open(RandomAccessFile input) async {
    final length = await input.length();
    if (length < _headerLength + _digestLength) {
      throw const BackupFormatException('The backup file is incomplete.');
    }
    final head = await input.read(_headerLength);
    for (var i = 0; i < plainMagic.length; i++) {
      if (head.length != _headerLength || head[i] != plainMagic[i]) {
        throw const BackupFormatException('This is not a backup file.');
      }
    }
    if (head[4] > plainFormatVersion) throw const BackupTooNewException();
    if (head[4] < 1) {
      throw const BackupFormatException('The backup file is damaged.');
    }
    final capture = _Capture();
    final hash = sha256.startChunkedConversion(capture)..add(head);
    return PlainSource._(input, length - _digestLength, capture, hash);
  }

  final RandomAccessFile _in;
  final int _dataEnd;
  final _Capture _capture;
  final ByteConversionSink _hash;
  int _position = _headerLength;

  @override
  Future<Uint8List> read(int n) async {
    if (_position + n > _dataEnd) {
      throw const BackupFormatException('The backup file is incomplete.');
    }
    final data = await _in.read(n);
    if (data.length != n) {
      throw const BackupFormatException('The backup file is incomplete.');
    }
    _hash.add(data);
    _position += n;
    return data;
  }

  /// Checks that nothing follows the data and that the hash matches.
  @override
  Future<void> finish() async {
    if (_position != _dataEnd) {
      throw const BackupFormatException('The backup file has extra data.');
    }
    final stored = await _in.read(_digestLength);
    _hash.close();
    final actual = _capture.value!.bytes;
    var same = stored.length == _digestLength;
    for (var i = 0; same && i < _digestLength; i++) {
      if (stored[i] != actual[i]) same = false;
    }
    if (!same) {
      throw const BackupFormatException('The backup file is damaged.');
    }
  }
}
