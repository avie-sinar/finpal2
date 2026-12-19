import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:finance_planner/core/database/tables/common.dart';
import 'package:path/path.dart' as p;

/// A file copied into the store's staging area and hashed, but not yet
/// committed. It becomes permanent only through [FileStore.commit], after the
/// database rows that refer to it exist.
class StagedFile {
  const StagedFile({
    required this.id,
    required this.tempPath,
    required this.relativePath,
    required this.sha256,
    required this.sizeBytes,
    required this.mimeType,
    required this.role,
  });

  /// Becomes the `app_files.id`.
  final String id;
  final String tempPath;

  /// Final location below the store root, always with `/` separators.
  final String relativePath;
  final String sha256;
  final int sizeBytes;
  final String mimeType;

  /// `original`, `page`, `thumbnail` or `category_icon`.
  final String role;
}

/// What [FileStore.reconcile] found and did.
class ReconcileReport {
  const ReconcileReport({
    required this.removedTemp,
    required this.removedOrphans,
    required this.missing,
  });

  /// Stale files removed from the staging area.
  final int removedTemp;

  /// Files on disk that no record refers to, removed.
  final int removedOrphans;

  /// Relative paths that records refer to but that are not on disk. These are
  /// reported, never "fixed": the user may be able to restore them.
  final List<String> missing;
}

/// App-private file storage.
///
/// Layout below [root]:
/// * `tmp/`: staging area, emptied by [reconcile];
/// * `files/YYYY/MM/<id>.<ext>`: committed files.
///
/// Records store only the path relative to [root], never an absolute path, so
/// the app can be restored on another device or after the directory moves.
/// Committed files are never rewritten; an edit (crop, rotate) is a new file.
class FileStore {
  FileStore(this.root, {DateTime Function()? now}) : _now = now ?? DateTime.now;

  final Directory root;
  final DateTime Function() _now;

  static const String _tmpDir = 'tmp';
  static const String _filesDir = 'files';

  /// Copies [source] into staging and hashes the copy.
  Future<StagedFile> stage(
    File source, {
    required String mimeType,
    String role = 'page',
  }) async {
    final id = newId();
    final temp = await _newTemp(id);
    await source.copy(temp.path);
    return _describe(id, temp, mimeType, role);
  }

  /// Writes [bytes] into staging and hashes them.
  Future<StagedFile> stageBytes(
    List<int> bytes, {
    required String mimeType,
    String role = 'page',
  }) async {
    final id = newId();
    final temp = await _newTemp(id);
    await temp.writeAsBytes(bytes, flush: true);
    return _describe(id, temp, mimeType, role);
  }

  Future<File> _newTemp(String id) async {
    final dir = Directory(p.join(root.path, _tmpDir));
    await dir.create(recursive: true);
    return File(p.join(dir.path, '$id.part'));
  }

  Future<StagedFile> _describe(
    String id,
    File temp,
    String mimeType,
    String role,
  ) async {
    final digest = await sha256.bind(temp.openRead()).first;
    final size = await temp.length();
    final now = _now().toUtc();
    final relative = '$_filesDir/${now.year.toString().padLeft(4, '0')}/'
        '${now.month.toString().padLeft(2, '0')}/'
        '$id.${extensionForMime(mimeType)}';
    return StagedFile(
      id: id,
      tempPath: temp.path,
      relativePath: relative,
      sha256: digest.toString(),
      sizeBytes: size,
      mimeType: mimeType,
      role: role,
    );
  }

  /// Moves a staged file to its final location. Throws if the staged file is
  /// gone or the move fails.
  Future<void> commit(StagedFile staged) async {
    final target = resolve(staged.relativePath);
    await target.parent.create(recursive: true);
    final source = File(staged.tempPath);
    try {
      await source.rename(target.path);
    } on FileSystemException {
      // rename can fail across file systems; fall back to copy and delete.
      if (!await source.exists()) rethrow;
      await source.copy(target.path);
      await source.delete();
    }
  }

  /// Deletes a staged file that will not be committed.
  Future<void> discard(StagedFile staged) async {
    final temp = File(staged.tempPath);
    if (await temp.exists()) await temp.delete();
  }

  /// Deletes a committed file (used to undo a half-finished save).
  Future<void> deleteCommitted(String relativePath) async {
    final file = resolve(relativePath);
    if (await file.exists()) await file.delete();
  }

  /// The file for a stored relative path. Rejects anything that could escape
  /// [root] (absolute paths, `..`, empty segments).
  File resolve(String relativePath) {
    final parts = relativePath.split('/');
    final bad = relativePath.isEmpty ||
        relativePath.startsWith('/') ||
        relativePath.contains(r'\') ||
        parts.any((s) => s.isEmpty || s == '.' || s == '..');
    if (bad) {
      throw ArgumentError.value(relativePath, 'relativePath', 'Unsafe path');
    }
    return File(p.joinAll([root.path, ...parts]));
  }

  /// Cleans up after crashes and reports problems.
  ///
  /// * Staging files older than [grace] are removed.
  /// * Files below `files/` that are not in [registered] and are older than
  ///   [grace] are removed. The grace period protects a save that is in
  ///   progress.
  /// * Registered paths that are not on disk are listed in the report.
  Future<ReconcileReport> reconcile(
    Set<String> registered, {
    Duration grace = const Duration(hours: 1),
  }) async {
    final now = DateTime.now();
    bool old(File f) => now.difference(f.lastModifiedSync()) >= grace;

    var removedTemp = 0;
    final tmp = Directory(p.join(root.path, _tmpDir));
    if (await tmp.exists()) {
      await for (final entity in tmp.list()) {
        if (entity is File && old(entity)) {
          await entity.delete();
          removedTemp++;
        }
      }
    }

    var removedOrphans = 0;
    final onDisk = <String>{};
    final files = Directory(p.join(root.path, _filesDir));
    if (await files.exists()) {
      await for (final entity in files.list(recursive: true)) {
        if (entity is! File) continue;
        final relative =
            p.split(p.relative(entity.path, from: root.path)).join('/');
        if (registered.contains(relative)) {
          onDisk.add(relative);
        } else if (old(entity)) {
          await entity.delete();
          removedOrphans++;
        }
      }
    }

    final missing = [
      for (final path in registered)
        if (!onDisk.contains(path)) path,
    ]..sort();

    return ReconcileReport(
      removedTemp: removedTemp,
      removedOrphans: removedOrphans,
      missing: missing,
    );
  }
}

/// File extension (without the dot) for a MIME type.
String extensionForMime(String mimeType) => switch (mimeType.toLowerCase()) {
      'image/jpeg' || 'image/jpg' => 'jpg',
      'image/png' => 'png',
      'image/webp' => 'webp',
      'image/heic' => 'heic',
      'application/pdf' => 'pdf',
      _ => 'bin',
    };

/// The hash stored in `documents.content_hash`: the file's own SHA-256 for a
/// single page, otherwise the SHA-256 of the page hashes joined by commas, in
/// page order.
String combinedContentHash(List<String> pageHashes) {
  if (pageHashes.length == 1) return pageHashes.single;
  return sha256.convert(utf8.encode(pageHashes.join(','))).toString();
}

/// The content hash for a document being saved: computed from the originals
/// where a page has one, so pages sharing one original (an imported PDF)
/// count once and a cropped photo hashes as the photo.
String contentHashForPages(
  List<StagedFile> pages,
  List<StagedFile?>? originals,
) =>
    combinedContentHash([
      ...{
        for (var i = 0; i < pages.length; i++)
          originals?[i]?.sha256 ?? pages[i].sha256,
      },
    ]);
