// Scores the receipt parser against a folder of OCR text files.
//
//   dart run tool/receipt_accuracy.dart [folder] [--show]
//
// `folder` defaults to test/fixtures/receipts. For every `NAME.txt` the tool
// looks for `NAME.expected.json`; cases without one are parsed but not scored.
// `--show` prints what the parser extracted for each case.
//
// Everything runs on this machine. Nothing is uploaded or logged elsewhere.

import 'dart:io';

import 'package:finance_planner/features/documents/domain/receipt_parser/receipt_accuracy.dart';
import 'package:finance_planner/features/documents/domain/receipt_parser/receipt_parser.dart';

import '../test/support/receipt_fixtures.dart';

void main(List<String> args) {
  final show = args.contains('--show');
  final positional = args.where((a) => !a.startsWith('--')).toList();
  final folder = positional.isEmpty
      ? 'test/fixtures/receipts'
      : positional.first;

  if (!Directory(folder).existsSync()) {
    stderr.writeln('Folder not found: $folder');
    exitCode = 2;
    return;
  }

  final cases = loadReceiptCases(folder);
  if (cases.isEmpty) {
    stderr.writeln('No .txt files in $folder');
    exitCode = 2;
    return;
  }

  const parser = ReceiptParser();
  final now = DateTime.now();
  final today = DateTime.utc(now.year, now.month, now.day);

  if (show) {
    for (final c in cases) {
      stdout
        ..writeln('== ${c.name}')
        ..write(describeParsedReceipt(parser.parse(c.pages, today: today)));
    }
  }

  final scored = cases.where((c) => c.expected.isNotEmpty).toList();
  if (scored.isEmpty) {
    stdout.writeln('No expectations found; nothing to score.');
    return;
  }
  stdout.write(ReceiptAccuracy.evaluate(parser, scored, today: today).format());
}
