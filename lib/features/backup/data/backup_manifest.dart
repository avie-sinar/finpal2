import 'dart:convert';
import 'dart:typed_data';

import 'package:finance_planner/features/backup/data/backup_format.dart';
import 'package:finance_planner/features/backup/domain/backup_errors.dart';

const String backupAppId = 'finance_planner';

/// The first entry of every backup: what it is and when it was made.
class BackupManifest {
  const BackupManifest({
    required this.schemaVersion,
    required this.createdAtUtcMillis,
    required this.fileCount,
    required this.totalBytes,
  });

  /// The database schema the backup was made with.
  final int schemaVersion;
  final int createdAtUtcMillis;

  /// Stored receipt files (not counting the database).
  final int fileCount;

  /// Bytes of the database and the stored files together, before encryption.
  final int totalBytes;

  Uint8List toBytes() => Uint8List.fromList(
        utf8.encode(
          jsonEncode({
            'app': backupAppId,
            'formatVersion': backupFormatVersion,
            'schemaVersion': schemaVersion,
            'createdAt': createdAtUtcMillis,
            'fileCount': fileCount,
            'totalBytes': totalBytes,
          }),
        ),
      );

  static BackupManifest fromBytes(Uint8List bytes) {
    const damaged = BackupFormatException('The backup file is damaged.');
    final Object? json;
    try {
      json = jsonDecode(utf8.decode(bytes));
    } on FormatException {
      throw damaged;
    }
    if (json is! Map<String, Object?> || json['app'] != backupAppId) {
      throw const BackupFormatException('This is not a backup of this app.');
    }
    final format = json['formatVersion'];
    if (format is! int) throw damaged;
    if (format > backupFormatVersion) throw const BackupTooNewException();
    final schema = json['schemaVersion'];
    final created = json['createdAt'];
    final count = json['fileCount'];
    final total = json['totalBytes'];
    if (schema is! int ||
        schema < 1 ||
        created is! int ||
        count is! int ||
        count < 0 ||
        total is! int ||
        total < 0) {
      throw damaged;
    }
    return BackupManifest(
      schemaVersion: schema,
      createdAtUtcMillis: created,
      fileCount: count,
      totalBytes: total,
    );
  }
}
