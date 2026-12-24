import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:finance_planner/features/backup/data/backup_container.dart';
import 'package:finance_planner/features/backup/data/backup_format.dart';
import 'package:finance_planner/features/backup/domain/backup_errors.dart';

/// Turns the password into the file's key (PBKDF2-HMAC-SHA256). This is the
/// slow step on purpose; run backups in a background isolate.
Future<SecretKey> deriveBackupKey(String password, BackupHeader header) {
  final kdf = Pbkdf2(
    macAlgorithm: Hmac.sha256(),
    iterations: header.iterations,
    bits: 256,
  );
  return kdf.deriveKeyFromPassword(password: password, nonce: header.salt);
}

/// A different nonce for every chunk: the random base with the chunk number
/// mixed into its last eight bytes.
Uint8List chunkNonce(Uint8List base, int index) {
  final nonce = Uint8List.fromList(base);
  final tail = ByteData.sublistView(nonce, 4);
  tail.setUint64(0, tail.getUint64(0) ^ index);
  return nonce;
}

/// What each chunk authenticates besides its own bytes: the header, its
/// position, and whether it is the last. That stops chunks being reordered,
/// dropped from the end, or moved between files.
Uint8List chunkAad(Uint8List headerBytes, int index, {required bool isFinal}) {
  final aad = Uint8List(headerBytes.length + 9)
    ..setRange(0, headerBytes.length, headerBytes);
  final view = ByteData.sublistView(aad, headerBytes.length);
  view.setUint64(0, index);
  aad[aad.length - 1] = isFinal ? 1 : 0;
  return aad;
}

Uint8List _randomBytes(Random random, int length) =>
    Uint8List.fromList([for (var i = 0; i < length; i++) random.nextInt(256)]);

/// Encrypts what is written to it, a chunk at a time, into [out].
class EncryptingSink implements ByteSink {
  EncryptingSink._(this._out, this._header, this._headerBytes, this._key)
    : _buffer = Uint8List(_header.chunkSize);

  /// Writes the header and derives the key. [random] is for tests only.
  static Future<EncryptingSink> open(
    RandomAccessFile out, {
    required String password,
    int iterations = defaultKdfIterations,
    int chunkSize = defaultChunkSize,
    Random? random,
  }) async {
    final rng = random ?? Random.secure();
    final header = BackupHeader(
      iterations: iterations,
      salt: _randomBytes(rng, 16),
      baseNonce: _randomBytes(rng, 12),
      chunkSize: chunkSize,
    );
    final headerBytes = header.encode();
    final key = await deriveBackupKey(password, header);
    await out.writeFrom(headerBytes);
    return EncryptingSink._(out, header, headerBytes, key);
  }

  final RandomAccessFile _out;
  final BackupHeader _header;
  final Uint8List _headerBytes;
  final SecretKey _key;
  final Uint8List _buffer;
  final AesGcm _aes = AesGcm.with256bits();
  int _filled = 0;
  int _index = 0;

  @override
  Future<void> add(Uint8List data) async {
    var offset = 0;
    while (offset < data.length) {
      final take = min(data.length - offset, _buffer.length - _filled);
      _buffer.setRange(_filled, _filled + take, data, offset);
      _filled += take;
      offset += take;
      if (_filled == _buffer.length) {
        await _writeChunk(_buffer, isFinal: false);
        _filled = 0;
      }
    }
  }

  /// Writes the last chunk (possibly empty) and flushes. Always call this;
  /// without it the file is rejected as cut short.
  Future<void> close() async {
    await _writeChunk(
      Uint8List.sublistView(_buffer, 0, _filled),
      isFinal: true,
    );
    _filled = 0;
    await _out.flush();
  }

  Future<void> _writeChunk(Uint8List plain, {required bool isFinal}) async {
    final box = await _aes.encrypt(
      plain,
      secretKey: _key,
      nonce: chunkNonce(_header.baseNonce, _index),
      aad: chunkAad(_headerBytes, _index, isFinal: isFinal),
    );
    final length = box.cipherText.length + box.mac.bytes.length;
    final prefix = ByteData(4)
      ..setUint32(0, length | (isFinal ? 0x80000000 : 0));
    await _out.writeFrom(prefix.buffer.asUint8List());
    await _out.writeFrom(box.cipherText);
    await _out.writeFrom(box.mac.bytes);
    _index++;
  }
}

/// Reads and decrypts a backup file as a stream of bytes.
class DecryptingSource implements VerifiedSource {
  DecryptingSource._(this._in, this._header, this._headerBytes, this._key);

  static Future<DecryptingSource> open(
    RandomAccessFile input,
    String password,
  ) async {
    final headerBytes = await input.read(BackupHeader.length);
    final header = BackupHeader.decode(headerBytes);
    final key = await deriveBackupKey(password, header);
    return DecryptingSource._(input, header, headerBytes, key);
  }

  final RandomAccessFile _in;
  final BackupHeader _header;
  final Uint8List _headerBytes;
  final SecretKey _key;
  final AesGcm _aes = AesGcm.with256bits();
  Uint8List _chunk = Uint8List(0);
  int _pos = 0;
  int _index = 0;
  bool _finalSeen = false;

  @override
  Future<Uint8List> read(int n) async {
    final out = Uint8List(n);
    var filled = 0;
    while (filled < n) {
      if (_pos == _chunk.length) {
        if (!await _nextChunk()) {
          throw const BackupFormatException('The backup file is incomplete.');
        }
        continue;
      }
      final take = min(n - filled, _chunk.length - _pos);
      out.setRange(filled, filled + take, _chunk, _pos);
      filled += take;
      _pos += take;
    }
    return out;
  }

  /// Checks that nothing follows the data: no leftover bytes, no further
  /// chunks, nothing after the last chunk.
  @override
  Future<void> finish() async {
    const extra = BackupFormatException('The backup file has extra data.');
    if (_pos != _chunk.length) throw extra;
    while (!_finalSeen) {
      await _nextChunk();
      if (_chunk.isNotEmpty) throw extra;
    }
    if (await _in.position() != await _in.length()) throw extra;
  }

  Future<bool> _nextChunk() async {
    if (_finalSeen) return false;
    const incomplete = BackupFormatException('The backup file is incomplete.');
    final prefix = await _in.read(4);
    if (prefix.length != 4) throw incomplete;
    final word = ByteData.sublistView(prefix).getUint32(0);
    final isFinal = word & 0x80000000 != 0;
    final length = word & 0x7FFFFFFF;
    if (length < 16 || length > _header.chunkSize + 16) {
      throw const BackupFormatException('The backup file is damaged.');
    }
    final data = await _in.read(length);
    if (data.length != length) throw incomplete;
    final cipher = Uint8List.sublistView(data, 0, length - 16);
    final mac = Mac(Uint8List.sublistView(data, length - 16));
    try {
      final plain = await _aes.decrypt(
        SecretBox(
          cipher,
          nonce: chunkNonce(_header.baseNonce, _index),
          mac: mac,
        ),
        secretKey: _key,
        aad: chunkAad(_headerBytes, _index, isFinal: isFinal),
      );
      _chunk = plain is Uint8List ? plain : Uint8List.fromList(plain);
    } on SecretBoxAuthenticationError {
      // Only the first chunk can tell a wrong password from damage.
      if (_index == 0) throw const BackupPasswordException();
      throw const BackupFormatException('The backup file is damaged.');
    }
    _pos = 0;
    _index++;
    _finalSeen = isFinal;
    return true;
  }
}
