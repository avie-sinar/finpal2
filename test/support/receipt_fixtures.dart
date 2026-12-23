import 'dart:convert';
import 'dart:io';

import 'package:finance_planner/features/documents/domain/receipt_parser/receipt_accuracy.dart';

/// Pages in a fixture file are separated by this line.
const String receiptPageSeparator = '===PAGE===';

/// Loads every `*.txt` in [directory] as a [ReceiptCase], sorted by name.
///
/// A sibling `NAME.expected.json` supplies expectations; without one the case
/// is parsed but not scored (useful for dumping real OCR text with `--show`).
List<ReceiptCase> loadReceiptCases(String directory) {
  final files =
      Directory(directory)
          .listSync()
          .whereType<File>()
          .where((f) => f.path.endsWith('.txt'))
          .toList()
        ..sort((a, b) => a.path.compareTo(b.path));

  return [
    for (final file in files)
      ReceiptCase(
        name: file.uri.pathSegments.last,
        pages: [
          for (final page in file.readAsStringSync().split(
            receiptPageSeparator,
          ))
            page.split('\n'),
        ],
        expected: _readExpected(
          File('${file.path.substring(0, file.path.length - 4)}.expected.json'),
        ),
      ),
  ];
}

Map<String, Object?> _readExpected(File file) {
  if (!file.existsSync()) return const <String, Object?>{};
  final decoded = jsonDecode(file.readAsStringSync());
  return (decoded as Map<String, dynamic>).cast<String, Object?>();
}
