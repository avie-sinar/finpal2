import 'dart:io';

import 'package:finance_planner/features/documents/domain/ocr_models.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

/// Reads text from a receipt image. An interface so the pipeline can be tested
/// without the plugin and the engine can be swapped later.
abstract interface class ReceiptTextRecognizer {
  /// Lines of text with bounding boxes. Throws if the image cannot be read.
  Future<List<OcrLine>> recognize(File image);

  Future<void> dispose();
}

/// On-device recognition with Google ML Kit (Latin script, which covers
/// English and Malay). The image never leaves the phone.
class MlKitTextRecognizer implements ReceiptTextRecognizer {
  MlKitTextRecognizer()
      : _recognizer = TextRecognizer(script: TextRecognitionScript.latin);

  final TextRecognizer _recognizer;

  @override
  Future<List<OcrLine>> recognize(File image) async {
    final result = await _recognizer.processImage(InputImage.fromFile(image));
    return [
      for (final block in result.blocks)
        for (final line in block.lines)
          OcrLine(
            line.text,
            left: line.boundingBox.left,
            top: line.boundingBox.top,
            right: line.boundingBox.right,
            bottom: line.boundingBox.bottom,
          ),
    ];
  }

  @override
  Future<void> dispose() => _recognizer.close();
}

final receiptTextRecognizerProvider = Provider<ReceiptTextRecognizer>((ref) {
  final recognizer = MlKitTextRecognizer();
  ref.onDispose(recognizer.dispose);
  return recognizer;
});
