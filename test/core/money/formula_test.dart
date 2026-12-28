import 'package:finance_planner/core/money/formula.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('evaluateFormula', () {
    test('adds, subtracts, multiplies and divides', () {
      expect(evaluateFormula('12.50+3'), '15.50');
      expect(evaluateFormula('20-4.5'), '15.50');
      expect(evaluateFormula('3*4'), '12.00');
      expect(evaluateFormula('10/4'), '2.50');
    });

    test('respects precedence and parentheses', () {
      expect(evaluateFormula('2+3*4'), '14.00');
      expect(evaluateFormula('(2+3)*4'), '20.00');
      expect(evaluateFormula('((1+1))*(2+2)'), '8.00');
    });

    test('ignores spaces and thousands commas', () {
      expect(evaluateFormula(' 1,000 + 250 '), '1250.00');
    });

    test('accepts the x and division signs', () {
      expect(evaluateFormula('6×7'), '42.00');
      expect(evaluateFormula('9÷2'), '4.50');
    });

    test('handles signs', () {
      expect(evaluateFormula('-5+8'), '3.00');
      expect(evaluateFormula('5*-2'), '-10.00');
      expect(evaluateFormula('+5'), '5.00');
    });

    test('rounds to the currency decimals', () {
      expect(evaluateFormula('10/3'), '3.33');
      expect(evaluateFormula('2/3'), '0.67');
      expect(evaluateFormula('0.1+0.2'), '0.30');
      expect(evaluateFormula('10/3', decimals: 0), '3');
      expect(evaluateFormula('1/3', decimals: 3), '0.333');
    });

    test('a plain number is returned in the same form', () {
      expect(evaluateFormula('42'), '42.00');
      expect(evaluateFormula('.5+.5'), '1.00');
    });

    test('anything that is not a formula gives null', () {
      expect(evaluateFormula(''), isNull);
      expect(evaluateFormula('G+1'), isNull);
      expect(evaluateFormula('abc'), isNull);
      expect(evaluateFormula('1+'), isNull);
      expect(evaluateFormula('*2'), isNull);
      expect(evaluateFormula('(1+2'), isNull);
      expect(evaluateFormula('1+2)'), isNull);
      expect(evaluateFormula('1++'), isNull);
      expect(evaluateFormula(r'$5+1'), isNull);
      expect(evaluateFormula('1/0'), isNull);
      expect(evaluateFormula('1..2'), isNull);
      expect(evaluateFormula('2^3'), isNull);
      expect(evaluateFormula('1e5'), isNull);
    });

    test('absurdly large results are refused', () {
      expect(evaluateFormula('999999999999*10'), isNull);
    });
  });

  test('looksLikeFormula tells formulas from numbers', () {
    expect(looksLikeFormula('12.5'), isFalse);
    expect(looksLikeFormula('-12.5'), isFalse);
    expect(looksLikeFormula('1+1'), isTrue);
    expect(looksLikeFormula('(5)'), isTrue);
  });
}
