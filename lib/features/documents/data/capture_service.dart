import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_mlkit_document_scanner/google_mlkit_document_scanner.dart';
import 'package:image_picker/image_picker.dart';

/// Where a receipt image comes from.
enum CaptureSource {
  /// The document scanner: edge detection, crop and clean-up (Android).
  scanner,

  /// The plain camera.
  camera,

  /// Existing photos from the gallery (several allowed).
  gallery,

  /// One PDF file.
  pdf,
}

/// Brings receipt images in. An interface so screens can be tested without
/// platform plugins.
abstract interface class ReceiptCaptureService {
  /// The captured or chosen images, in page order. Empty when the user
  /// cancelled.
  Future<List<File>> capture(CaptureSource source);
}

class PluginCaptureService implements ReceiptCaptureService {
  PluginCaptureService({ImagePicker? picker})
      : _picker = picker ?? ImagePicker();

  final ImagePicker _picker;

  @override
  Future<List<File>> capture(CaptureSource source) async {
    switch (source) {
      case CaptureSource.scanner:
        return _scan();
      case CaptureSource.camera:
        final shot = await _picker.pickImage(source: ImageSource.camera);
        return shot == null ? const [] : [File(shot.path)];
      case CaptureSource.gallery:
        final picked = await _picker.pickMultiImage();
        return [for (final x in picked) File(x.path)];
      case CaptureSource.pdf:
        final chosen = await FilePicker.pickFile(
          type: FileType.custom,
          allowedExtensions: const ['pdf'],
        );
        final path = chosen?.path;
        return path == null ? const [] : [File(path)];
    }
  }

  Future<List<File>> _scan() async {
    final scanner = DocumentScanner(
      options: DocumentScannerOptions(
        documentFormats: {DocumentFormat.jpeg},
        mode: ScannerMode.full,
        pageLimit: 10,
        isGalleryImport: true,
      ),
    );
    try {
      final result = await scanner.scanDocument();
      final Object? images = result.images;
      if (images is! List) return const [];
      return [for (final path in images) File(path.toString())];
    } finally {
      await scanner.close();
    }
  }
}

final receiptCaptureServiceProvider = Provider<ReceiptCaptureService>(
  (ref) => PluginCaptureService(),
);
