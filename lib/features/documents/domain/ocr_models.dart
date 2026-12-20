/// OCR output types and row reconstruction. Pure Dart.
library;

/// One recognised line of text with its bounding box (image pixels).
///
/// The box is optional so tests and non-geometric sources can supply text
/// only; without boxes, lines are used in the order given.
class OcrLine {
  const OcrLine(
    this.text, {
    this.left,
    this.top,
    this.right,
    this.bottom,
  });

  final String text;
  final double? left;
  final double? top;
  final double? right;
  final double? bottom;

  bool get hasBox =>
      left != null && top != null && right != null && bottom != null;

  double get centerY => (top! + bottom!) / 2;
  double get height => bottom! - top!;
}

/// Joins lines that sit on the same visual row.
///
/// Text recognisers return a receipt's left column (item names, labels) and
/// right column (amounts) as separate blocks, so "TOTAL" and "12.30" arrive as
/// two lines. Merging them by vertical position gives the parser the
/// "TOTAL 12.30" row the paper shows.
///
/// Two lines share a row when their vertical overlap is at least half of the
/// smaller one's height. Within a row, text is ordered left to right. If any
/// line has no box, the input order is kept unchanged.
List<String> mergeIntoRows(List<OcrLine> lines) {
  if (lines.any((l) => !l.hasBox)) {
    return [for (final l in lines) l.text];
  }
  final sorted = [...lines]..sort((a, b) => a.centerY.compareTo(b.centerY));

  final rows = <_Row>[];
  for (final line in sorted) {
    if (rows.isNotEmpty && rows.last.accepts(line)) {
      rows.last.add(line);
    } else {
      rows.add(_Row()..add(line));
    }
  }
  return [for (final row in rows) row.text];
}

class _Row {
  final List<OcrLine> _members = [];
  double _top = 0;
  double _bottom = 0;

  void add(OcrLine line) {
    _members.add(line);
    // The row's extent is the mean of its members, so one tall outlier does
    // not swallow the next row.
    _top =
        _members.map((m) => m.top!).reduce((a, b) => a + b) / _members.length;
    _bottom = _members.map((m) => m.bottom!).reduce((a, b) => a + b) /
        _members.length;
  }

  bool accepts(OcrLine line) {
    final smaller =
        (_bottom - _top) < line.height ? (_bottom - _top) : line.height;
    if (smaller <= 0) return false;
    final overlap = (line.bottom! < _bottom ? line.bottom! : _bottom) -
        (line.top! > _top ? line.top! : _top);
    return overlap >= smaller * 0.5;
  }

  String get text {
    final ordered = [..._members]..sort((a, b) => a.left!.compareTo(b.left!));
    return ordered
        .map((m) => m.text.trim())
        .where((t) => t.isNotEmpty)
        .join(' ');
  }
}
