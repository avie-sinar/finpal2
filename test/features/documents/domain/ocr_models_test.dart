import 'package:finance_planner/features/documents/domain/ocr_models.dart';
import 'package:flutter_test/flutter_test.dart';

OcrLine _line(String text, double left, double top, double bottom) =>
    OcrLine(text, left: left, top: top, right: left + 50, bottom: bottom);

void main() {
  test('joins a label and its amount from separate blocks', () {
    final rows = mergeIntoRows([
      _line('TOTAL', 10, 100, 120),
      _line('12.30', 300, 102, 122),
    ]);
    expect(rows, ['TOTAL 12.30']);
  });

  test('orders rows top to bottom and cells left to right', () {
    final rows = mergeIntoRows([
      _line('B-right', 300, 200, 220),
      _line('A-left', 10, 100, 120),
      _line('B-left', 10, 201, 221),
      _line('A-right', 300, 99, 119),
    ]);
    expect(rows, ['A-left A-right', 'B-left B-right']);
  });

  test('keeps rows apart when they do not overlap', () {
    final rows = mergeIntoRows([
      _line('one', 10, 100, 120),
      _line('two', 10, 125, 145),
    ]);
    expect(rows, ['one', 'two']);
  });

  test('keeps rows apart when the overlap is under half a line', () {
    final rows = mergeIntoRows([
      _line('one', 10, 100, 120),
      _line('two', 200, 115, 135),
    ]);
    expect(rows, ['one', 'two']);
  });

  test('keeps the given order when any line has no box', () {
    final rows = mergeIntoRows([
      const OcrLine('second'),
      _line('first', 10, 100, 120),
    ]);
    expect(rows, ['second', 'first']);
  });

  test('handles no lines and skips blank cells', () {
    expect(mergeIntoRows(const []), isEmpty);
    expect(
      mergeIntoRows([_line('  ', 10, 100, 120), _line('x', 80, 100, 120)]),
      ['x'],
    );
  });
}
