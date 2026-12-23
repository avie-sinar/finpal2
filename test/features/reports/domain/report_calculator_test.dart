import 'package:finance_planner/features/reports/domain/report_calculator.dart';
import 'package:flutter_test/flutter_test.dart';

const _parents = <String, String?>{
  'food': null,
  'cafe': 'food',
  'fuel': null,
  'fun': null,
};

void main() {
  group('rollUp', () {
    test('subcategories are reported under their parent', () {
      final rolled = rollUp({
        'food': 5000,
        'cafe': 3000,
        'fuel': 1000,
        null: 200,
      }, _parents);
      expect(rolled, {'food': 8000, 'fuel': 1000, null: 200});
    });

    test('an unknown category stays as it is', () {
      expect(rollUp({'gone': 100}, _parents), {'gone': 100});
    });
  });

  group('spendingSlices', () {
    test('largest first, with shares of the whole', () {
      final slices = spendingSlices({
        'food': 6000,
        'fuel': 3000,
        'fun': 1000,
      }, _parents);
      expect(slices.map((s) => s.categoryId), ['food', 'fuel', 'fun']);
      expect(slices.map((s) => s.shareBasisPoints), [6000, 3000, 1000]);
      expect(slices.every((s) => s.kind == SliceKind.category), isTrue);
    });

    test('subcategories add to their parent', () {
      final slices = spendingSlices({'food': 1000, 'cafe': 2500}, _parents);
      expect(slices.single.categoryId, 'food');
      expect(slices.single.totalMinor, 3500);
      expect(slices.single.shareBasisPoints, 10000);
    });

    test('uncategorised spending is its own slice', () {
      final slices = spendingSlices({'food': 1000, null: 4000}, _parents);
      expect(slices.first.kind, SliceKind.uncategorised);
      expect(slices.first.categoryId, isNull);
      expect(slices.first.totalMinor, 4000);
    });

    test('the smallest are folded into one other slice', () {
      final byCategory = <String?, int>{
        for (var i = 0; i < 9; i++) 'c$i': (9 - i) * 100,
      };
      final slices = spendingSlices(byCategory, const {}, maxSlices: 4);
      expect(slices, hasLength(4));
      expect(slices.take(3).map((s) => s.categoryId), ['c0', 'c1', 'c2']);
      final other = slices.last;
      expect(other.kind, SliceKind.other);
      // c3..c8 = 600+500+400+300+200+100
      expect(other.totalMinor, 2100);
      expect(slices.fold<int>(0, (s, e) => s + e.totalMinor), 4500);
    });

    test('exactly maxSlices categories are not folded', () {
      final slices = spendingSlices(
        {'food': 3, 'fuel': 2, 'fun': 1},
        _parents,
        maxSlices: 3,
      );
      expect(slices.any((s) => s.kind == SliceKind.other), isFalse);
    });

    test('ties are ordered by id so the order is stable', () {
      final slices = spendingSlices({'fun': 100, 'fuel': 100}, _parents);
      expect(slices.map((s) => s.categoryId), ['fuel', 'fun']);
    });

    test('zero and negative totals are left out; empty gives nothing', () {
      expect(spendingSlices({'food': 0}, _parents), isEmpty);
      expect(spendingSlices(const {}, _parents), isEmpty);
    });

    test('shares round down', () {
      final slices = spendingSlices({'food': 1, 'fuel': 2}, _parents);
      expect(slices.map((s) => s.shareBasisPoints), [6666, 3333]);
    });
  });

  group('buildTrend', () {
    test('months oldest first, ending at the end month', () {
      final trend = buildTrend(
        endMonth: DateTime(2026, 12, 20),
        months: 3,
        incomeByMonth: {'2026-12': 500000, '2026-10': 400000},
        expenseByMonth: {'2026-12': 300000, '2026-11': 100000},
      );
      expect(trend.map((m) => m.month), [
        DateTime(2026, 10),
        DateTime(2026, 11),
        DateTime(2026, 12),
      ]);
      expect(trend.map((m) => m.incomeMinor), [400000, 0, 500000]);
      expect(trend.map((m) => m.expenseMinor), [0, 100000, 300000]);
      expect(trend.map((m) => m.netMinor), [400000, -100000, 200000]);
    });

    test('crosses a year boundary', () {
      final trend = buildTrend(
        endMonth: DateTime(2027, 2),
        months: 4,
        incomeByMonth: const {},
        expenseByMonth: const {},
      );
      expect(trend.first.month, DateTime(2026, 11));
      expect(trend.last.month, DateTime(2027, 2));
      expect(trend, hasLength(4));
    });

    test('a month with no data has zero totals', () {
      final trend = buildTrend(
        endMonth: DateTime(2026, 12),
        months: 1,
        incomeByMonth: const {},
        expenseByMonth: const {},
      );
      expect(trend.single.incomeMinor, 0);
      expect(trend.single.netMinor, 0);
    });
  });

  group('compareMonths', () {
    test('biggest change first, with change and percentage', () {
      final changes = compareMonths(
        current: {'food': 12000, 'fuel': 5000, 'fun': 0},
        previous: {'food': 10000, 'fuel': 9000, 'fun': 500},
        parentOf: _parents,
      );
      expect(changes.map((c) => c.categoryId), ['fuel', 'food', 'fun']);
      final fuel = changes.first;
      expect(fuel.changeMinor, -4000);
      expect(fuel.changeBasisPoints, -4444);
      expect(changes[1].changeMinor, 2000);
      expect(changes[1].changeBasisPoints, 2000);
    });

    test('a category with no spending before has no percentage', () {
      final changes = compareMonths(
        current: {'fun': 700},
        previous: const {},
        parentOf: _parents,
      );
      expect(changes.single.changeMinor, 700);
      expect(changes.single.changeBasisPoints, isNull);
    });

    test('subcategories roll up in both months', () {
      final changes = compareMonths(
        current: {'food': 1000, 'cafe': 2000},
        previous: {'cafe': 1000},
        parentOf: _parents,
      );
      expect(changes.single.categoryId, 'food');
      expect(changes.single.currentMinor, 3000);
      expect(changes.single.previousMinor, 1000);
    });

    test('empty categories and uncategorised spending', () {
      final changes = compareMonths(
        current: {null: 300, 'food': 0},
        previous: {'food': 0},
        parentOf: _parents,
      );
      expect(changes.single.categoryId, isNull);
      expect(changes.single.currentMinor, 300);
    });

    test('totals add up both months', () {
      final changes = compareMonths(
        current: {'food': 12000, 'fuel': 5000},
        previous: {'food': 10000, 'fuel': 9000},
        parentOf: _parents,
      );
      final totals = comparisonTotals(changes);
      expect(totals.current, 17000);
      expect(totals.previous, 19000);
    });

    test('a decrease to zero is a full drop', () {
      final changes = compareMonths(
        current: const {},
        previous: {'fun': 500},
        parentOf: _parents,
      );
      expect(changes.single.changeBasisPoints, -10000);
    });
  });
}
