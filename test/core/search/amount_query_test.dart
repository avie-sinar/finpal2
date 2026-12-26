import 'package:finance_planner/core/search/amount_query.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  bool matches(String query, int minor, {int exponent = 2}) =>
      AmountQuery.parse(query)!.matches(minor, exponent: exponent);

  group('parse', () {
    test('ordinary text is not an amount', () {
      for (final text in [
        '',
        '  ',
        'milk',
        'a5',
        '5 apples',
        '<',
        '<=',
        '>x',
      ]) {
        expect(AmountQuery.parse(text), isNull, reason: text);
      }
    });

    test('a bare number is an amount that also searches text', () {
      for (final text in ['5', '5.50', '1,234.5', 'RM 5', 'rm5', r'$5', '.5']) {
        final q = AmountQuery.parse(text);
        expect(q, isNotNull, reason: text);
        expect(q!.alsoMatchesText, isTrue, reason: text);
      }
    });

    test('operators and ranges only search amounts', () {
      for (final text in [
        '<5',
        '<=5',
        '>5',
        '>=5',
        '=5',
        '=<5',
        '=>5',
        '< 5',
        '>= RM 5.00',
        '5..10',
        '5 to 10',
        '5.5..10',
      ]) {
        final q = AmountQuery.parse(text);
        expect(q, isNotNull, reason: text);
        expect(q!.alsoMatchesText, isFalse, reason: text);
      }
    });

    test('more than two decimals is not an amount', () {
      expect(AmountQuery.parse('5.123'), isNull);
    });
  });

  group('matches', () {
    test('equal', () {
      expect(matches('5', 500), isTrue);
      expect(matches('5', 501), isFalse);
      expect(matches('5.5', 550), isTrue);
      expect(matches('=5', 500), isTrue);
      expect(matches('1,234.50', 123450), isTrue);
    });

    test('less than and less or equal', () {
      expect(matches('<5', 499), isTrue);
      expect(matches('<5', 500), isFalse);
      expect(matches('<=5', 500), isTrue);
      expect(matches('<=5', 501), isFalse);
      expect(matches('=<5', 500), isTrue);
    });

    test('more than and more or equal', () {
      expect(matches('>5', 501), isTrue);
      expect(matches('>5', 500), isFalse);
      expect(matches('>=5', 500), isTrue);
      expect(matches('>=5', 499), isFalse);
      expect(matches('=>5', 500), isTrue);
    });

    test('ranges include both ends and accept either order', () {
      expect(matches('5..10', 500), isTrue);
      expect(matches('5..10', 1000), isTrue);
      expect(matches('5..10', 1001), isFalse);
      expect(matches('5..10', 499), isFalse);
      expect(matches('10 to 5', 700), isTrue);
    });

    test('zero-decimal currencies compare in whole units', () {
      expect(matches('500', 500, exponent: 0), isTrue);
      expect(matches('<=500', 501, exponent: 0), isFalse);
      expect(matches('>500', 501, exponent: 0), isTrue);
      // 5.50 cannot equal a whole number of yen.
      expect(matches('5.5', 5, exponent: 0), isFalse);
      expect(matches('5.5', 6, exponent: 0), isFalse);
      // Less than 5.50 means up to 5; more than 5.50 means from 6.
      expect(matches('<5.5', 5, exponent: 0), isTrue);
      expect(matches('<5.5', 6, exponent: 0), isFalse);
      expect(matches('>5.5', 6, exponent: 0), isTrue);
    });
  });

  group('condition', () {
    test('builds SQL with minor-unit arguments', () {
      final lt = AmountQuery.parse('<5')!.condition('t.amount_minor');
      expect(lt.sql, '(t.amount_minor <= ?)');
      expect(lt.args, [499]);
      final range = AmountQuery.parse('5..10')!.condition('x');
      expect(range.sql, '(x >= ? AND x <= ?)');
      expect(range.args, [500, 1000]);
      final eq = AmountQuery.parse('5')!.condition('x');
      expect(eq.args, [500, 500]);
    });

    test('an amount no whole minor unit can equal never matches', () {
      final q = AmountQuery.parse('5.5')!.condition('x', exponent: 0);
      expect(q.sql, '0');
      expect(q.args, isEmpty);
    });
  });
}
