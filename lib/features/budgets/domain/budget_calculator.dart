/// Pure budget rules. Amounts are integer minor units of the default
/// currency; nothing here touches the database.
library;

/// Spending at or above this share of a limit counts as "near the limit".
const int nearLimitBasisPoints = 8000;

enum BudgetStatus {
  ok('On track'),
  near('Near the limit'),
  over('Over budget');

  const BudgetStatus(this.label);
  final String label;
}

/// One category's budget for one month.
class BudgetLine {
  const BudgetLine({
    required this.categoryId,
    required this.limitMinor,
    required this.spentMinor,
    required this.isOverride,
  });

  final String categoryId;
  final int limitMinor;

  /// Spending in the category and its subcategories this month.
  final int spentMinor;

  /// True when this month has its own limit instead of the recurring one.
  final bool isOverride;

  /// What is left; negative when over.
  int get remainingMinor => limitMinor - spentMinor;

  /// Spent as basis points of the limit (10000 = 100%); null when the limit
  /// is zero, where a percentage has no meaning.
  int? get usedBasisPoints =>
      limitMinor == 0 ? null : spentMinor * 10000 ~/ limitMinor;

  BudgetStatus get status {
    if (spentMinor > limitMinor) return BudgetStatus.over;
    final used = usedBasisPoints;
    if (used != null && used >= nearLimitBasisPoints) return BudgetStatus.near;
    return BudgetStatus.ok;
  }
}

/// The limits for a month: the recurring limits, with this month's own
/// limits replacing them category by category.
Map<String, int> resolveLimits({
  required Map<String, int> recurring,
  required Map<String, int> overrides,
}) => {...recurring, ...overrides};

/// Spending for [categoryId] including its direct subcategories.
///
/// [parentOf] maps a category to its parent (null or absent for a top-level
/// category). Only one level is rolled up, matching how categories nest.
int spentIncludingChildren({
  required String categoryId,
  required Map<String, int> spentByCategory,
  required Map<String, String?> parentOf,
}) {
  var total = spentByCategory[categoryId] ?? 0;
  for (final entry in spentByCategory.entries) {
    if (entry.key != categoryId && parentOf[entry.key] == categoryId) {
      total += entry.value;
    }
  }
  return total;
}

/// The month's budget view.
class BudgetMonth {
  const BudgetMonth({
    required this.lines,
    required this.totalLimitMinor,
    required this.totalSpentOnBudgetedMinor,
    required this.unbudgetedSpentMinor,
  });

  /// Most used first, so trouble is at the top.
  final List<BudgetLine> lines;
  final int totalLimitMinor;

  /// Spending inside budgeted categories (subcategories included).
  final int totalSpentOnBudgetedMinor;

  /// Expense spending in categories that have no budget, plus uncategorised.
  final int unbudgetedSpentMinor;

  int get totalRemainingMinor => totalLimitMinor - totalSpentOnBudgetedMinor;
  int get overCount => lines.where((l) => l.status == BudgetStatus.over).length;
}

/// Builds the month view.
///
/// [spentByCategory] is expense spending by category id (an empty-string key
/// is not used; uncategorised spending is passed as [uncategorisedMinor]).
BudgetMonth buildBudgetMonth({
  required Map<String, int> recurring,
  required Map<String, int> overrides,
  required Map<String, int> spentByCategory,
  required Map<String, String?> parentOf,
  int uncategorisedMinor = 0,
}) {
  final limits = resolveLimits(recurring: recurring, overrides: overrides);
  final lines = <BudgetLine>[
    for (final entry in limits.entries)
      BudgetLine(
        categoryId: entry.key,
        limitMinor: entry.value,
        spentMinor: spentIncludingChildren(
          categoryId: entry.key,
          spentByCategory: spentByCategory,
          parentOf: parentOf,
        ),
        isOverride: overrides.containsKey(entry.key),
      ),
  ]..sort(_mostUsedFirst);

  // Spending that sits in a budgeted category, directly or through its
  // parent, is "on budget"; each expense is counted once even when a parent
  // and a child are both budgeted.
  var onBudget = 0;
  var offBudget = uncategorisedMinor;
  for (final entry in spentByCategory.entries) {
    final parent = parentOf[entry.key];
    final covered =
        limits.containsKey(entry.key) ||
        (parent != null && limits.containsKey(parent));
    if (covered) {
      onBudget += entry.value;
    } else {
      offBudget += entry.value;
    }
  }

  return BudgetMonth(
    lines: lines,
    totalLimitMinor: limits.values.fold(0, (a, b) => a + b),
    totalSpentOnBudgetedMinor: onBudget,
    unbudgetedSpentMinor: offBudget,
  );
}

int _mostUsedFirst(BudgetLine a, BudgetLine b) {
  int key(BudgetLine l) {
    // Over-budget zero limits sort first; unused zero limits last.
    final used = l.usedBasisPoints;
    if (used != null) return used;
    return l.spentMinor > 0 ? 1 << 40 : -1;
  }

  final byUse = key(b).compareTo(key(a));
  return byUse != 0 ? byUse : a.categoryId.compareTo(b.categoryId);
}
