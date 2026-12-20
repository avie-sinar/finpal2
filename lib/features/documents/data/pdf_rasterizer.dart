import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pdfx/pdfx.dart';

/// Turns the pages of a PDF into PNG images so they can be read like photos.
abstract interface class PdfRasterizer {
  /// PNG bytes per page, in order. Throws [FormatException] when the PDF has
  /// more than [maxPages] pages, and any other error if it cannot be opened.
  Future<List<Uint8List>> rasterize(File pdf, {int maxPages = 10});
}

/// Rendering with `pdfx`. Pages are scaled so the longer side is about
/// [targetLongSide] pixels, enough for text recognition on a small receipt.
class PdfxRasterizer implements PdfRasterizer {
  const PdfxRasterizer({this.targetLongSide = 2200, this.maxScale = 4});

  final double targetLongSide;
  final double maxScale;

  @override
  Future<List<Uint8List>> rasterize(File pdf, {int maxPages = 10}) async {
    final document = await PdfDocument.openFile(pdf.path);
    try {
      if (document.pagesCount > maxPages) {
        throw FormatException('More than $maxPages pages');
      }
      final pages = <Uint8List>[];
      for (var number = 1; number <= document.pagesCount; number++) {
        final page = await document.getPage(number);
        try {
          final longSide = page.width > page.height ? page.width : page.height;
          var scale = targetLongSide / longSide;
          if (scale > maxScale) scale = maxScale;
          if (scale < 1) scale = 1;
          final rendered = await page.render(
            width: page.width * scale,
            height: page.height * scale,
            format: PdfPageImageFormat.png,
            backgroundColor: '#FFFFFF',
          );
          if (rendered == null) {
            throw StateError('A PDF page could not be rendered');
          }
          pages.add(rendered.bytes);
        } finally {
          await page.close();
        }
      }
      return pages;
    } finally {
      await document.close();
    }
  }
}

final pdfRasterizerProvider = Provider<PdfRasterizer>(
  (ref) => const PdfxRasterizer(),
);
