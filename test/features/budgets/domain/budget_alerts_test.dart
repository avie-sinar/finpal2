import 'package:finance_planner/features/budgets/domain/budget_alerts.dart';
import 'package:finance_planner/features/budgets/domain/budget_calculator.dart';
import 'package:flutter_test/flutter_test.dart';

BudgetLine _line(String id, int limit, int spent) => BudgetLine(
      categoryId: id,
      limitMinor: limit,
      spentMinor: spent,
      isOverride: false,
    );

List<String> _ids(List<BudgetAlert> alerts) =>
    [for (final a in alerts) '${a.categoryId}:${a.status.name}'];

List<BudgetAlert> _decide(
  List<BudgetLine> lines, {
  Map<String, BudgetStatus> sent = const {},
  bool near = true,
  bool over = true,
}) =>
    decideBudgetAlerts(
      lines: lines,
      alreadySent: sent,
      nearEnabled: near,
      overEnabled: over,
    );

void main() {
  group('decideBudgetAlerts', () {
    test('nothing for lines that are on track', () {
      expect(_decide([_line('a', 10000, 7999)]), isEmpty);
    });

    test('near at 80 percent', () {
      expect(_ids(_decide([_line('a', 10000, 8000)])), ['a:near']);
    });

    test('over above the limit', () {
      expect(_ids(_decide([_line('a', 10000, 10001)])), ['a:over']);
    });

    test('exactly at the limit is still only near', () {
      expect(_ids(_decide([_line('a', 10000, 10000)])), ['a:near']);
    });

    test('a near alert is not repeated', () {
      expect(
        _decide(
          [_line('a', 10000, 9000)],
          sent: {'a': BudgetStatus.near},
        ),
        isEmpty,
      );
    });

    test('going from near to over alerts once more', () {
      expect(
        _ids(
          _decide(
            [_line('a', 10000, 12000)],
            sent: {'a': BudgetStatus.near},
          ),
        ),
        ['a:over'],
      );
    });

    test('an over alert is not repeated, and nothing comes back later', () {
      final sent = {'a': BudgetStatus.over};
      expect(_decide([_line('a', 10000, 12000)], sent: sent), isEmpty);
      // The limit was raised and the line is near again: still quiet.
      expect(_decide([_line('a', 20000, 18000)], sent: sent), isEmpty);
    });

    test('a jump straight past the limit gives only the over alert', () {
      expect(_ids(_decide([_line('a', 10000, 20000)])), ['a:over']);
    });

    test('each category is decided on its own', () {
      final alerts = _decide(
        [_line('a', 10000, 9000), _line('b', 10000, 100), _line('c', 100, 500)],
        sent: {'a': BudgetStatus.near},
      );
      expect(_ids(alerts), ['c:over']);
    });

    test('disabled kinds raise nothing', () {
      final lines = [_line('a', 10000, 9000), _line('b', 10000, 20000)];
      expect(_decide(lines, near: false, over: false), isEmpty);
      expect(_ids(_decide(lines, near: false)), ['b:over']);
      expect(_ids(_decide(lines, over: false)), ['a:near']);
    });

    test('a zero limit with spending is over', () {
      expect(_ids(_decide([_line('a', 0, 1)])), ['a:over']);
      expect(_decide([_line('a', 0, 0)]), isEmpty);
    });
  });

  group('budgetAlertId', () {
    test('is stable and distinguishes month, category and level', () {
      final base = budgetAlertId('2026-12', 'a', BudgetStatus.near);
      expect(budgetAlertId('2026-12', 'a', BudgetStatus.near), base);
      expect(budgetAlertId('2027-01', 'a', BudgetStatus.near), isNot(base));
      expect(budgetAlertId('2026-12', 'b', BudgetStatus.near), isNot(base));
      expect(budgetAlertId('2026-12', 'a', BudgetStatus.over), isNot(base));
      expect(base, inInclusiveRange(0, 0x7fffffff));
    });
  });

  group('budgetAlertText', () {
    test('names the category and level and nothing else', () {
      final near = budgetAlertText('Groceries', BudgetStatus.near);
      final over = budgetAlertText('Groceries', BudgetStatus.over);
      expect(near.title, 'Groceries budget');
      expect(near.body, 'Nearly used up this month');
      expect(over.body, 'Over budget this month');
      expect('${near.title}${near.body}${over.body}',
          isNot(contains(RegExp(r'\d'))));
    });
  });
}
