import 'dart:io';

import 'package:finance_planner/features/documents/data/document_providers.dart';
import 'package:finance_planner/features/documents/data/file_store.dart';
import 'package:finance_planner/features/documents/domain/document_models.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:share_plus/share_plus.dart';

/// Hands files to the system share sheet. An interface so tests need no
/// platform.
abstract interface class FileSharer {
  Future<void> shareFiles(List<File> files, {String? subject});
}

class SharePlusSharer implements FileSharer {
  const SharePlusSharer();

  @override
  Future<void> shareFiles(List<File> files, {String? subject}) async {
    await SharePlus.instance.share(
      ShareParams(
        files: [for (final f in files) XFile(f.path)],
        subject: subject,
      ),
    );
  }
}

/// A file name made only of letters, digits, spaces and `. _ -`, so every
/// target app and file system accepts it.
String exportFileName(LedgerDocument document, String extension, {int? page}) {
  final base = [
    document.merchant ?? document.kind.label,
    if (document.documentDate != null) document.documentDate!,
  ].join(' ');
  final cleaned = base
      .replaceAll(RegExp(r'[^A-Za-z0-9 ._-]'), '')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  final stem = cleaned.isEmpty ? 'Document' : cleaned;
  final suffix = page == null ? '' : ' page $page';
  return '$stem$suffix.$extension';
}

/// Builds shareable copies of a document. Copies go to a temporary folder so
/// the app's private files are never handed out, and a shared name never
/// reveals their internal ones.
class DocumentExporter {
  DocumentExporter(this._store, this._tempDirectory);

  final FileStore _store;
  final Future<Directory> Function() _tempDirectory;

  /// One A4 page per document page, image scaled to fit. Supports JPEG and
  /// PNG pages; throws [FormatException] for other types (HEIC, WebP).
  Future<File> exportPdf(DocumentDetail detail) async {
    final pdf = pw.Document(title: exportFileName(detail.document, 'pdf'));
    for (final page in detail.pages) {
      final bytes = await _store.resolve(page.relativePath).readAsBytes();
      if (page.mimeType != 'image/jpeg' && page.mimeType != 'image/png') {
        throw const FormatException('This page type cannot be put in a PDF');
      }
      final image = pw.MemoryImage(bytes);
      pdf.addPage(
        pw.Page(
          pageFormat: PdfPageFormat.a4,
          margin: const pw.EdgeInsets.all(24),
          build: (_) => pw.Center(
            child: pw.Image(image, fit: pw.BoxFit.contain),
          ),
        ),
      );
    }
    final out = await _newFile(exportFileName(detail.document, 'pdf'));
    return out.writeAsBytes(await pdf.save(), flush: true);
  }

  /// Copies of the page images.
  Future<List<File>> exportImages(DocumentDetail detail) async {
    final files = <File>[];
    for (final page in detail.pages) {
      final source = _store.resolve(page.relativePath);
      final ext = extensionForMime(page.mimeType);
      final name = exportFileName(
        detail.document,
        ext,
        page: detail.pages.length == 1 ? null : page.pageNo,
      );
      files.add(await source.copy((await _newFile(name)).path));
    }
    return files;
  }

  /// Each export goes in its own folder so equal names never collide.
  Future<File> _newFile(String name) async {
    final root = await _tempDirectory();
    final folder = await root.createTemp('export');
    return File('${folder.path}/$name');
  }

  /// Removes the temporary copies (best effort).
  Future<void> cleanUp(List<File> files) async {
    for (final file in files) {
      try {
        final folder = file.parent;
        if (await folder.exists()) await folder.delete(recursive: true);
      } on Object {
        // Temporary files are cleaned by the system eventually.
      }
    }
  }
}

final fileSharerProvider =
    Provider<FileSharer>((ref) => const SharePlusSharer());

final documentExporterProvider = FutureProvider<DocumentExporter>((ref) async {
  final store = await ref.watch(fileStoreProvider.future);
  return DocumentExporter(store, getTemporaryDirectory);
});
