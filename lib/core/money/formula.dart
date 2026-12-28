/// Evaluates a typed formula such as `12.50 + 3 * 2` for amount fields.
///
/// Understands numbers, `+ - * /` (also `×` and `÷`), parentheses and a
/// leading sign. Thousands commas and spaces are ignored. Anything else, a
/// letter or symbol, a half-finished formula or a division by zero, is not a
/// formula and gives null so the caller can leave the field alone.
///
/// The result is rounded to [decimals] places (half away from zero) and
/// returned as plain text such as `18.50`, ready to put back in the field.
String? evaluateFormula(String text, {int decimals = 2}) {
  final source = text.replaceAll(',', '').replaceAll(RegExp(r'\s'), '');
  if (source.isEmpty) return null;
  final value = _Parser(source).parse();
  if (value == null || !value.isFinite || value.abs() >= 1e12) return null;
  final scale = _pow10(decimals);
  final scaled = (value * scale).round();
  return _format(scaled, decimals);
}

/// True when [text] holds an operator (so it is a formula, not just a
/// number).
bool looksLikeFormula(String text) {
  final body = text.trim().replaceFirst(RegExp(r'^[+-]'), '');
  return RegExp(r'[+\-*/×÷()]').hasMatch(body);
}

double _pow10(int n) {
  var v = 1.0;
  for (var i = 0; i < n; i++) {
    v *= 10;
  }
  return v;
}

String _format(int scaled, int decimals) {
  final negative = scaled < 0;
  final digits = scaled.abs().toString().padLeft(decimals + 1, '0');
  final whole = digits.substring(0, digits.length - decimals);
  final fraction = digits.substring(digits.length - decimals);
  final body = decimals == 0 ? whole : '$whole.$fraction';
  return negative && scaled != 0 ? '-$body' : body;
}

class _Parser {
  _Parser(this._s);

  final String _s;
  int _i = 0;
  bool _failed = false;

  double? parse() {
    final value = _expression();
    if (_failed || _i != _s.length) return null;
    return value;
  }

  String? get _peek => _i < _s.length ? _s[_i] : null;

  double _expression() {
    var value = _term();
    while (!_failed) {
      final c = _peek;
      if (c == '+') {
        _i++;
        value += _term();
      } else if (c == '-') {
        _i++;
        value -= _term();
      } else {
        break;
      }
    }
    return value;
  }

  double _term() {
    var value = _factor();
    while (!_failed) {
      final c = _peek;
      if (c == '*' || c == '×') {
        _i++;
        value *= _factor();
      } else if (c == '/' || c == '÷') {
        _i++;
        final divisor = _factor();
        if (divisor == 0) {
          _failed = true;
          return 0;
        }
        value /= divisor;
      } else {
        break;
      }
    }
    return value;
  }

  double _factor() {
    final c = _peek;
    if (c == '-') {
      _i++;
      return -_factor();
    }
    if (c == '+') {
      _i++;
      return _factor();
    }
    if (c == '(') {
      _i++;
      final value = _expression();
      if (_peek != ')') {
        _failed = true;
        return 0;
      }
      _i++;
      return value;
    }
    return _number();
  }

  double _number() {
    final match = RegExp(r'\d+(?:\.\d*)?|\.\d+').matchAsPrefix(_s, _i);
    if (match == null) {
      _failed = true;
      return 0;
    }
    _i = match.end;
    return double.parse(match.group(0)!.replaceFirst(RegExp(r'\.$'), ''));
  }
}
