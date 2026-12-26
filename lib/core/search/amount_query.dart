import 'dart:math' as math;

/// An amount typed into a search box: `25`, `RM 25.50`, `<=5`, `> 100`,
/// `>=10`, `=7.20` or a range such as `5..20` / `5 to 20`.
///
/// A plain number (`25`) means "exactly this amount", and the caller should
/// also search text for it, since names and notes can contain digits. A
/// comparison or range is only ever an amount search.
///
/// Amounts are kept as whole hundredths, so no floating point is involved.
class AmountQuery {
  const AmountQuery._({
    required this.operator,
    required this.hundredths,
    this.upperHundredths,
  });

  /// The comparison: `=`, `<`, `<=`, `>`, `>=` or `..` for a range.
  final String operator;
  final int hundredths;

  /// The top of a range; null for every other operator.
  final int? upperHundredths;

  /// True for a bare number, which should match text as well as amounts. A
  /// typed operator, even "=", is an amount search only.
  bool get alsoMatchesText => operator == '=';

  static const String _number =
      r'(?:rm|myr|\$)?\s*(\d[\d,]*(?:\.\d{1,2})?|\.\d{1,2})';

  static final RegExp _comparison = RegExp(
    '^(<=|>=|=<|=>|<|>|=)\\s*$_number\$',
    caseSensitive: false,
  );
  static final RegExp _range = RegExp(
    '^$_number\\s*(?:\\.\\.|to)\\s*$_number\$',
    caseSensitive: false,
  );
  static final RegExp _bare = RegExp('^$_number\$', caseSensitive: false);

  static int? _hundredths(String text) {
    final clean = text.replaceAll(',', '');
    final parts = clean.split('.');
    final whole = parts[0].isEmpty ? 0 : int.tryParse(parts[0]);
    if (whole == null) return null;
    final fraction = parts.length > 1 ? parts[1].padRight(2, '0') : '00';
    final cents = int.tryParse(fraction);
    if (cents == null) return null;
    return whole * 100 + cents;
  }

  /// Reads [input] as an amount search, or returns null when it is ordinary
  /// text that should be searched as words.
  static AmountQuery? parse(String input) {
    final text = input.trim();
    if (text.isEmpty) return null;

    final comparison = _comparison.firstMatch(text);
    if (comparison != null) {
      final value = _hundredths(comparison.group(2)!);
      if (value == null) return null;
      final op = switch (comparison.group(1)!) {
        '=<' => '<=',
        '=>' => '>=',
        final other => other,
      };
      return AmountQuery._explicitOp(op, value);
    }

    final range = _range.firstMatch(text);
    if (range != null) {
      final a = _hundredths(range.group(1)!);
      final b = _hundredths(range.group(2)!);
      if (a == null || b == null) return null;
      return AmountQuery._(
        operator: '..',
        hundredths: math.min(a, b),
        upperHundredths: math.max(a, b),
      );
    }

    final bare = _bare.firstMatch(text);
    if (bare != null) {
      final value = _hundredths(bare.group(1)!);
      if (value == null) return null;
      return AmountQuery._(operator: '=', hundredths: value);
    }
    return null;
  }

  factory AmountQuery._explicitOp(String operator, int hundredths) =>
      _ExplicitAmountQuery(operator, hundredths);

  /// The smallest and largest minor-unit amounts that match, for a currency
  /// with [exponent] decimal places. Either may be null (no limit). When no
  /// whole minor-unit amount can match, [lo] is greater than [hi].
  ({int? lo, int? hi}) bounds({int exponent = 2}) {
    final scale = math.pow(10, exponent).toInt();
    int floorOf(int h) => (h * scale) ~/ 100;
    int ceilOf(int h) => (h * scale + 99) ~/ 100;
    switch (operator) {
      case '<':
        return (lo: null, hi: ceilOf(hundredths) - 1);
      case '<=':
        return (lo: null, hi: floorOf(hundredths));
      case '>':
        return (lo: floorOf(hundredths) + 1, hi: null);
      case '>=':
        return (lo: ceilOf(hundredths), hi: null);
      case '..':
        return (lo: ceilOf(hundredths), hi: floorOf(upperHundredths!));
      default:
        return (lo: ceilOf(hundredths), hi: floorOf(hundredths));
    }
  }

  /// Whether [minor] (in a currency with [exponent] decimal places) matches.
  bool matches(int minor, {int exponent = 2}) {
    final b = bounds(exponent: exponent);
    if (b.lo != null && minor < b.lo!) return false;
    if (b.hi != null && minor > b.hi!) return false;
    if (b.lo != null && b.hi != null && b.lo! > b.hi!) return false;
    return true;
  }

  /// A SQL condition on [column] (holding minor units) and its arguments.
  ({String sql, List<int> args}) condition(String column, {int exponent = 2}) {
    final b = bounds(exponent: exponent);
    if (b.lo != null && b.hi != null && b.lo! > b.hi!) {
      return (sql: '0', args: const []);
    }
    final parts = <String>[];
    final args = <int>[];
    if (b.lo != null) {
      parts.add('$column >= ?');
      args.add(b.lo!);
    }
    if (b.hi != null) {
      parts.add('$column <= ?');
      args.add(b.hi!);
    }
    return (sql: '(${parts.join(' AND ')})', args: args);
  }
}

class _ExplicitAmountQuery extends AmountQuery {
  const _ExplicitAmountQuery(String operator, int hundredths)
    : super._(operator: operator, hundredths: hundredths);

  @override
  bool get alsoMatchesText => false;
}
