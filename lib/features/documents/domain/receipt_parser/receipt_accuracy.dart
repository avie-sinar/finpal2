/// Measures how well [ReceiptParser] reproduces hand-checked expectations.
///
/// Pure Dart. The CLI (`tool/receipt_accuracy.dart`) and the fixture test both
/// use it, so the numbers in the report are the numbers the tests enforce.
///
/// Each field of each case is scored as one of:
/// * **correct**: the parser's value equals the expectation;
/// * **wrong**: the parser produced a different value (the dangerous case,
///   because the user may not notice);
/// * **missing**: the parser returned nothing (safe: the user fills it in).
library;

import 'parsed_receipt.dart';
import 'receipt_parser.dart';

/// Fields scored by the report, in display order.
const List<String> receiptAccuracyFields = [
  'merchant',
  'date',
  'documentNumber',
  'subtotal',
  'tax',
  'serviceCharge',
  'rounding',
  'total',
  'paymentMethod',
  'kind',
  'items',
];

/// One document to score: OCR [pages] and the [expected] values.
///
/// [expected] uses the keys in [receiptAccuracyFields]. Only keys present are
/// scored. Money is in minor units, `date` is `YYYY-MM-DD`, `kind` is the enum
/// name, and each item is `[name, quantityMilli, unit, discount, total]`.
class ReceiptCase {
  const ReceiptCase({
    required this.name,
    required this.pages,
    this.expected = const <String, Object?>{},
  });

  final String name;
  final List<List<String>> pages;
  final Map<String, Object?> expected;
}

/// Score of one field across all cases.
class FieldScore {
  int correct = 0;
  int wrong = 0;
  int missing = 0;

  int get total => correct + wrong + missing;
}

/// The result of [ReceiptAccuracy.evaluate].
class AccuracyReport {
  AccuracyReport(this.caseCount);

  final int caseCount;
  final Map<String, FieldScore> fields = {
    for (final f in receiptAccuracyFields) f: FieldScore(),
  };

  /// One line per wrong or missing field: `case: field got X want Y`.
  final List<String> mismatches = [];

  int get totalCorrect => fields.values.fold(0, (s, f) => s + f.correct);
  int get totalScored => fields.values.fold(0, (s, f) => s + f.total);
  int get totalWrong => fields.values.fold(0, (s, f) => s + f.wrong);

  /// A fixed-width table plus the mismatch list.
  String format() {
    final b = StringBuffer()
      ..writeln('Receipt parser accuracy ($caseCount cases)')
      ..writeln('field            correct  wrong  missing  scored');
    for (final entry in fields.entries) {
      final s = entry.value;
      if (s.total == 0) continue;
      b.writeln(
        '${entry.key.padRight(16)}'
        '${'${s.correct}'.padLeft(8)}'
        '${'${s.wrong}'.padLeft(7)}'
        '${'${s.missing}'.padLeft(9)}'
        '${'${s.total}'.padLeft(8)}',
      );
    }
    final pct = totalScored == 0 ? 0.0 : totalCorrect * 100 / totalScored;
    b.writeln(
      'overall: $totalCorrect/$totalScored fields correct '
      '(${pct.toStringAsFixed(1)}%), $totalWrong wrong',
    );
    if (mismatches.isNotEmpty) {
      b.writeln('mismatches:');
      for (final m in mismatches) {
        b.writeln('  $m');
      }
    }
    return b.toString();
  }
}

/// Runs a parser over cases and scores it.
class ReceiptAccuracy {
  const ReceiptAccuracy._();

  static AccuracyReport evaluate(
    ReceiptParser parser,
    List<ReceiptCase> cases, {
    required DateTime today,
  }) {
    final report = AccuracyReport(cases.length);
    for (final c in cases) {
      final parsed = parser.parse(c.pages, today: today);
      for (final field in receiptAccuracyFields) {
        if (!c.expected.containsKey(field)) continue;
        final want = c.expected[field];
        final got = valueOf(parsed, field);
        final score = report.fields[field]!;
        if (got == null) {
          score.missing++;
          report.mismatches.add('${c.name}: $field missing, want $want');
        } else if (_deepEquals(got, want)) {
          score.correct++;
        } else {
          score.wrong++;
          report.mismatches.add('${c.name}: $field got $got, want $want');
        }
      }
    }
    return report;
  }

  /// The parser's value for [field] in the same shape used by expectations.
  static Object? valueOf(ParsedReceipt r, String field) {
    switch (field) {
      case 'merchant':
        return r.merchant?.value;
      case 'date':
        final d = r.date?.value;
        if (d == null) return null;
        return '${d.year.toString().padLeft(4, '0')}-'
            '${d.month.toString().padLeft(2, '0')}-'
            '${d.day.toString().padLeft(2, '0')}';
      case 'documentNumber':
        return r.documentNumber?.value;
      case 'subtotal':
        return r.subtotalMinor?.value;
      case 'tax':
        return r.taxMinor?.value;
      case 'serviceCharge':
        return r.serviceChargeMinor?.value;
      case 'rounding':
        return r.roundingMinor?.value;
      case 'total':
        return r.totalMinor?.value;
      case 'paymentMethod':
        return r.paymentMethod?.value;
      case 'kind':
        return r.kind.value.name;
      case 'items':
        // An empty item list counts as "nothing extracted".
        if (r.items.isEmpty) return null;
        return <Object?>[
          for (final i in r.items)
            <Object?>[
              i.name,
              i.quantityMilli,
              i.unitPriceMinor,
              i.discountMinor,
              i.totalMinor,
            ],
        ];
    }
    return null;
  }

  static bool _deepEquals(Object? a, Object? b) {
    if (a is List && b is List) {
      if (a.length != b.length) return false;
      for (var i = 0; i < a.length; i++) {
        if (!_deepEquals(a[i], b[i])) return false;
      }
      return true;
    }
    return a == b;
  }
}

/// Plain-text dump of a parse result, for the CLI's `--show` mode.
String describeParsedReceipt(ParsedReceipt r) {
  String f<T>(ParsedField<T>? field) => field == null
      ? '-'
      : '${field.value} (${field.confidence.toStringAsFixed(2)})';

  final b = StringBuffer()
    ..writeln('kind:           ${f(r.kind)}')
    ..writeln('merchant:       ${f(r.merchant)}')
    ..writeln('date:           ${f(r.date)}')
    ..writeln('documentNumber: ${f(r.documentNumber)}')
    ..writeln('subtotal:       ${f(r.subtotalMinor)}')
    ..writeln('tax:            ${f(r.taxMinor)}')
    ..writeln('serviceCharge:  ${f(r.serviceChargeMinor)}')
    ..writeln('rounding:       ${f(r.roundingMinor)}')
    ..writeln('total:          ${f(r.totalMinor)}')
    ..writeln('paymentMethod:  ${f(r.paymentMethod)}')
    ..writeln('items:');
  for (final i in r.items) {
    b.writeln(
      '  ${i.name} | qty ${i.quantityMilli} | unit ${i.unitPriceMinor} | '
      'disc ${i.discountMinor} | total ${i.totalMinor} '
      '(${i.confidence.toStringAsFixed(2)})',
    );
  }
  for (final w in r.warnings) {
    b.writeln('warning: $w');
  }
  return b.toString();
}
