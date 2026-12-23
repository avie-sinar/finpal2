import 'dart:io';

import 'package:drift/native.dart';
import 'package:finance_planner/core/database/app_database.dart';
import 'package:finance_planner/features/backup/data/backup_container.dart';
import 'package:finance_planner/features/backup/data/backup_crypto.dart';
import 'package:finance_planner/features/backup/data/backup_format.dart';
import 'package:finance_planner/features/backup/data/backup_manifest.dart';
import 'package:finance_planner/features/backup/domain/backup_errors.dart';
import 'package:path/path.dart' as p;

/// A consistent copy of the live database in [target], made while the app
/// keeps using it (`VACUUM INTO`).
Future<void> snapshotDatabase(AppDatabase db, File target) async {
  if (await target.exists()) await target.delete();
  final escaped = target.path.replaceAll("'", "''");
  await db.customStatement("VACUUM INTO '$escaped'");
}

/// Everything needed to write one backup. Plain values only, so a job can be
/// run in a background isolate.
class BackupJob {
  const BackupJob({
    required this.databaseSnapshot,
    required this.filesRoot,
    required this.output,
    required this.password,
    required this.schemaVersion,
    required this.createdAtUtcMillis,
    this.kdfIterations = defaultKdfIterations,
    this.chunkSize = defaultChunkSize,
  });

  /// A copy made by [snapshotDatabase]; never the live database file.
  final File databaseSnapshot;

  /// The receipt file store's folder. Its `tmp` folder (scans not yet saved)
  /// is left out.
  final Directory filesRoot;
  final File output;
  final String password;
  final int schemaVersion;
  final int createdAtUtcMillis;
  final int kdfIterations;
  final int chunkSize;
}

class BackupResult {
  const BackupResult({
    required this.sizeBytes,
    required this.fileCount,
    required this.totalBytes,
  });

  /// Size of the backup file.
  final int sizeBytes;
  final int fileCount;
  final int totalBytes;
}

/// Files below the store's root that belong in a backup, sorted so backups
/// of the same data are laid out the same way.
Future<List<File>> _storedFiles(Directory root) async {
  if (!await root.exists()) return const [];
  final files = <File>[];
  await for (final entity in root.list(recursive: true, followLinks: false)) {
    if (entity is! File) continue;
    final relative = p.posix.joinAll(
      p.split(p.relative(entity.path, from: root.path)),
    );
    if (relative == 'tmp' || relative.startsWith('tmp/')) continue;
    files.add(entity);
  }
  files.sort((a, b) => a.path.compareTo(b.path));
  return files;
}

/// Writes the encrypted backup file. The result appears under its final name
/// only when complete; a failure leaves nothing behind.
Future<BackupResult> runBackup(BackupJob job) async {
  final files = await _storedFiles(job.filesRoot);
  var totalBytes = await job.databaseSnapshot.length();
  for (final f in files) {
    totalBytes += await f.length();
  }
  final manifest = BackupManifest(
    schemaVersion: job.schemaVersion,
    createdAtUtcMillis: job.createdAtUtcMillis,
    fileCount: files.length,
    totalBytes: totalBytes,
  );

  final partial = File('${job.output.path}.partial');
  if (await partial.exists()) await partial.delete();
  final out = await partial.open(mode: FileMode.write);
  var outClosed = false;
  try {
    final sink = await EncryptingSink.open(
      out,
      password: job.password,
      iterations: job.kdfIterations,
      chunkSize: job.chunkSize,
    );
    final writer = ContainerWriter(sink);
    await writer.addBytes('manifest.json', manifest.toBytes());
    await writer.addFile('database.sqlite', job.databaseSnapshot);
    for (final file in files) {
      final relative = p.posix.joinAll(
        p.split(p.relative(file.path, from: job.filesRoot.path)),
      );
      await writer.addFile('store/$relative', file);
    }
    await writer.finish();
    await sink.close();
    await out.close();
    outClosed = true;
    await partial.rename(job.output.path);
  } on Object {
    if (!outClosed) await out.close();
    if (await partial.exists()) await partial.delete();
    rethrow;
  }
  return BackupResult(
    sizeBytes: await job.output.length(),
    fileCount: files.length,
    totalBytes: totalBytes,
  );
}

/// Reads [backup] from end to end, checking the password and every byte,
/// without writing anything. Used to confirm a new backup can be restored.
Future<BackupManifest> verifyBackup(File backup, String password) async {
  return _read(backup, password, target: null);
}

/// Decrypts [backup] into [target] (which should be empty): `database.sqlite`
/// and `store/...`. Returns the manifest.
Future<BackupManifest> extractBackup(
  File backup,
  String password,
  Directory target,
) async {
  await target.create(recursive: true);
  return _read(backup, password, target: target);
}

Future<BackupManifest> _read(
  File backup,
  String password, {
  required Directory? target,
}) async {
  final input = await backup.open();
  try {
    final source = await DecryptingSource.open(input, password);
    final reader = ContainerReader(source);
    BackupManifest? manifest;
    final seen = <String>{};
    for (
      var entry = await reader.next();
      entry != null;
      entry = await reader.next()
    ) {
      if (!isAllowedBackupPath(entry.path) || !seen.add(entry.path)) {
        throw const BackupFormatException('The backup file is damaged.');
      }
      if (manifest == null) {
        if (entry.path != 'manifest.json') {
          throw const BackupFormatException('The backup file is damaged.');
        }
        manifest = BackupManifest.fromBytes(
          await reader.readBytes(entry, limit: 64 * 1024),
        );
        continue;
      }
      if (target == null) continue; // verifying: next() skips the bytes
      final destination = File(
        p.joinAll([target.path, ...entry.path.split('/')]),
      );
      await destination.parent.create(recursive: true);
      final out = await destination.open(mode: FileMode.write);
      try {
        await reader.readInto(entry, out);
      } finally {
        await out.close();
      }
    }
    await source.finish();
    if (manifest == null || !seen.contains('database.sqlite')) {
      throw const BackupFormatException('The backup file is incomplete.');
    }
    if (manifest.schemaVersion > AppDatabase.currentSchemaVersion) {
      throw const BackupTooNewException();
    }
    return manifest;
  } finally {
    await input.close();
  }
}

/// Opens the restored database file (migrating it if it is from an older
/// version of the app) and checks it is a sound database of this app.
Future<void> validateBackupDatabase(File file) async {
  const unreadable = BackupFormatException(
    'The database in this backup cannot be read.',
  );
  final db = AppDatabase(NativeDatabase(file));
  try {
    final integrity = await db.customSelect('PRAGMA integrity_check').get();
    if (integrity.length != 1 ||
        integrity.single.read<String>('integrity_check') != 'ok') {
      throw unreadable;
    }
    final broken = await db.customSelect('PRAGMA foreign_key_check').get();
    if (broken.isNotEmpty) throw unreadable;
    await db.customSelect('SELECT count(*) AS c FROM transactions').get();
  } on BackupException {
    rethrow;
  } on Object {
    throw unreadable;
  } finally {
    await db.close();
  }
}
