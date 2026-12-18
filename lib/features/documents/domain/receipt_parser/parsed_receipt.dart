/// Result types of the receipt parser.
///
/// Pure Dart: no Flutter, Drift or platform imports, so the parser can be
/// tested (and run from the command line) without a device.
///
/// Every field carries a confidence in `0..1`. A field the parser could not
/// find is `null`, never a guess: the review screen shows blank fields for the
/// user to fill in rather than a plausible-looking wrong value.
library;

/// What kind of document the text looks like.
enum ParsedDocumentKind { receipt, invoice, bill }

/// A parsed value together with how sure the parser is about it (`0..1`).
class ParsedField<T> {
  const ParsedField(this.value, this.confidence);

  final T value;
  final double confidence;

  @override
  String toString() => 'ParsedField($value, ${confidence.toStringAsFixed(2)})';
}

/// One extracted line item. Money is in minor units, quantity in milli-units
/// (`2000` = 2), matching the rest of the app.
class ParsedItem {
  const ParsedItem({
    required this.name,
    required this.quantityMilli,
    required this.unitPriceMinor,
    required this.discountMinor,
    required this.totalMinor,
    required this.confidence,
  });

  final String name;
  final int quantityMilli;
  final int unitPriceMinor;
  final int discountMinor;

  /// Line total after discount.
  final int totalMinor;
  final double confidence;

  @override
  String toString() =>
      'ParsedItem($name, qty=$quantityMilli, unit=$unitPriceMinor, '
      'disc=$discountMinor, total=$totalMinor)';
}

/// Everything the parser could read from one document's OCR text.
class ParsedReceipt {
  const ParsedReceipt({
    required this.kind,
    this.merchant,
    this.date,
    this.documentNumber,
    this.subtotalMinor,
    this.taxMinor,
    this.serviceChargeMinor,
    this.roundingMinor,
    this.totalMinor,
    this.paymentMethod,
    this.items = const <ParsedItem>[],
    this.warnings = const <String>[],
  });

  final ParsedField<ParsedDocumentKind> kind;
  final ParsedField<String>? merchant;

  /// Calendar date (UTC midnight; only year, month and day are meaningful).
  final ParsedField<DateTime>? date;
  final ParsedField<String>? documentNumber;
  final ParsedField<int>? subtotalMinor;
  final ParsedField<int>? taxMinor;
  final ParsedField<int>? serviceChargeMinor;

  /// Signed: a negative value means the bill was rounded down.
  final ParsedField<int>? roundingMinor;
  final ParsedField<int>? totalMinor;

  /// One of `Cash`, `Debit card`, `Credit card`, `E-wallet`, `Bank transfer`.
  final ParsedField<String>? paymentMethod;
  final List<ParsedItem> items;

  /// Human-readable notes for the review screen ("total not found", ...).
  final List<String> warnings;
}
