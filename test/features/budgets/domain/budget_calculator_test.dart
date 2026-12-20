import 'package:finance_planner/features/budgets/domain/budget_calculator.dart';
import 'package:flutter_test/flutter_test.dart';

BudgetLine _line(int limit, int spent) => BudgetLine(
      categoryId: 'c',
      limitMinor: limit,
      spentMinor: spent,
      isOverride: false,
    );

void main() {
  group('BudgetLine', () {
    test('is on track below 80 percent', () {
      expect(_line(10000, 7999).status, BudgetStatus.ok);
      expect(_line(10000, 0).status, BudgetStatus.ok);
    });

    test('is near the limit from 80 percent up to and including the limit', () {
      expect(_line(10000, 8000).status, BudgetStatus.near);
      expect(_line(10000, 10000).status, BudgetStatus.near);
    });

    test('is over only above the limit', () {
      expect(_line(10000, 10001).status, BudgetStatus.over);
    });

    test('reports what is left, negative when over', () {
      expect(_line(10000, 2500).remainingMinor, 7500);
      expect(_line(10000, 12500).remainingMinor, -2500);
    });

    test('the used share is in basis points, rounded down', () {
      expect(_line(10000, 2500).usedBasisPoints, 2500);
      expect(_line(3, 1).usedBasisPoints, 3333);
    });

    test('a zero limit has no percentage and any spending is over', () {
      expect(_line(0, 0).usedBasisPoints, isNull);
      expect(_line(0, 0).status, BudgetStatus.ok);
      expect(_line(0, 1).status, BudgetStatus.over);
    });
  });

  group('resolveLimits', () {
    test('this month\'s limit replaces the recurring one', () {
      final limits = resolveLimits(
        recurring: {'food': 50000, 'fun': 20000},
        overrides: {'food': 60000},
      );
      expect(limits, {'food': 60000, 'fun': 20000});
    });

    test('a month can add a category the recurring budget lacks', () {
      final limits = resolveLimits(
        recurring: {'food': 50000},
        overrides: {'trip': 90000},
      );
      expect(limits, {'food': 50000, 'trip': 90000});
    });

    test('an override of zero is kept, not treated as missing', () {
      final limits =
          resolveLimits(recurring: {'fun': 20000}, overrides: {'fun': 0});
      expect(limits['fun'], 0);
    });
  });

  group('spentIncludingChildren', () {
    const parentOf = <String, String?>{'cafe': 'food', 'food': null};

    test('adds direct subcategories', () {
      expect(
        spentIncludingChildren(
          categoryId: 'food',
          spentByCategory: {'food': 5000, 'cafe': 3000, 'misc': 900},
          parentOf: parentOf,
        ),
        8000,
      );
    });

    test('a subcategory counts only its own spending', () {
      expect(
        spentIncludingChildren(
          categoryId: 'cafe',
          spentByCategory: {'food': 5000, 'cafe': 3000},
          parentOf: parentOf,
        ),
        3000,
      );
    });

    test('no spending is zero', () {
      expect(
        spentIncludingChildren(
          categoryId: 'food',
          spentByCategory: const {},
          parentOf: parentOf,
        ),
        0,
      );
    });
  });

  group('buildBudgetMonth', () {
    const parentOf = <String, String?>{'cafe': 'food'};

    test('combines limits, overrides and spending', () {
      final month = buildBudgetMonth(
        recurring: {'food': 50000, 'fun': 20000},
        overrides: {'food': 60000},
        spentByCategory: {'food': 30000, 'cafe': 15000, 'misc': 5000},
        parentOf: parentOf,
        uncategorisedMinor: 2000,
      );
      expect(month.lines.map((l) => l.categoryId), ['food', 'fun']);
      final food = month.lines.first;
      expect(food.limitMinor, 60000);
      expect(food.spentMinor, 45000);
      expect(food.isOverride, isTrue);
      expect(month.lines.last.isOverride, isFalse);
      expect(month.totalLimitMinor, 80000);
      expect(month.totalSpentOnBudgetedMinor, 45000);
      expect(month.unbudgetedSpentMinor, 7000);
      expect(month.totalRemainingMinor, 35000);
      expect(month.overCount, 0);
    });

    test('an expense is counted once when parent and child are budgeted', () {
      final month = buildBudgetMonth(
        recurring: {'food': 50000, 'cafe': 10000},
        overrides: const {},
        spentByCategory: {'food': 5000, 'cafe': 10000},
        parentOf: parentOf,
      );
      final byId = {for (final l in month.lines) l.categoryId: l};
      expect(byId['food']!.spentMinor, 15000);
      expect(byId['cafe']!.spentMinor, 10000);
      expect(month.totalSpentOnBudgetedMinor, 15000);
      expect(month.unbudgetedSpentMinor, 0);
    });

    test('most used comes first and overspent zero limits lead', () {
      final month = buildBudgetMonth(
        recurring: {'a': 10000, 'b': 10000, 'z': 0, 'idle': 0},
        overrides: const {},
        spentByCategory: {'a': 2000, 'b': 9000, 'z': 100},
        parentOf: const {},
      );
      expect(month.lines.map((l) => l.categoryId), ['z', 'b', 'a', 'idle']);
      expect(month.overCount, 1);
    });

    test('no budgets means everything is unbudgeted', () {
      final month = buildBudgetMonth(
        recurring: const {},
        overrides: const {},
        spentByCategory: {'food': 4000},
        parentOf: const {},
        uncategorisedMinor: 500,
      );
      expect(month.lines, isEmpty);
      expect(month.totalLimitMinor, 0);
      expect(month.unbudgetedSpentMinor, 4500);
    });
  });
}
