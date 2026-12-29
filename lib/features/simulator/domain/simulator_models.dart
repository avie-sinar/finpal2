/// Marks "all spending" as the target of a spending cut.
const String allSpendingKey = '*';

/// Marks spending with no category.
const String uncategorisedKey = '';

/// What an imagined change does.
enum LeverKind {
  spendingCut('Spend less'),
  incomeChange('Income changes'),
  oneOff('One-off amount'),
  recurring('New monthly cost'),
  pauseCommitment('Pause a commitment'),
  goalSaving('Save more for a goal');

  const LeverKind(this.label);
  final String label;
}

/// One imagined change. Which fields are used depends on [kind]:
///
/// - spendingCut: [categoryKey], [categoryName], [percent] (0 to 100),
///   [fromMonth]
/// - incomeChange: [percent] (negative for a drop), [fromMonth]
/// - oneOff: [label], [amountMinor] (positive money in, negative money out),
///   [fromMonth] (the month it happens)
/// - recurring: [label], [amountMinor] (a monthly cost, positive), [fromMonth],
///   [toMonth] (null for no end)
///
/// - pauseCommitment: [refId] (the commitment), [label] (its name),
///   [amountMinor] (what it costs in a month), [fromMonth], [toMonth]
/// - goalSaving: [refId] (the goal), [label] (its name), [amountMinor]
///   (extra put aside each month), [fromMonth], [toMonth]
///
/// Months count from 1, the month after the current one.
class Lever {
  const Lever({
    required this.id,
    required this.kind,
    this.label = '',
    this.categoryKey = allSpendingKey,
    this.categoryName = 'All spending',
    this.percent = 0,
    this.amountMinor = 0,
    this.fromMonth = 1,
    this.toMonth,
    this.refId = '',
  });

  factory Lever.fromJson(Map<String, Object?> json) => Lever(
    id: json['id']! as String,
    kind: LeverKind.values.firstWhere(
      (k) => k.name == json['kind'],
      orElse: () => LeverKind.oneOff,
    ),
    label: (json['label'] as String?) ?? '',
    categoryKey: (json['categoryKey'] as String?) ?? allSpendingKey,
    categoryName: (json['categoryName'] as String?) ?? 'All spending',
    percent: ((json['percent'] as num?) ?? 0).toDouble(),
    amountMinor: ((json['amountMinor'] as num?) ?? 0).toInt(),
    fromMonth: ((json['fromMonth'] as num?) ?? 1).toInt(),
    toMonth: (json['toMonth'] as num?)?.toInt(),
    refId: (json['refId'] as String?) ?? '',
  );

  final String id;
  final LeverKind kind;
  final String label;
  final String categoryKey;
  final String categoryName;
  final double percent;
  final int amountMinor;
  final int fromMonth;
  final int? toMonth;

  /// The commitment or goal this change is about.
  final String refId;

  Map<String, Object?> toJson() => {
    'id': id,
    'kind': kind.name,
    'label': label,
    'categoryKey': categoryKey,
    'categoryName': categoryName,
    'percent': percent,
    'amountMinor': amountMinor,
    'fromMonth': fromMonth,
    'toMonth': toMonth,
    'refId': refId,
  };

  bool activeIn(int month) =>
      month >= fromMonth && (toMonth == null || month <= toMonth!);
}

/// Average spending in one category.
class CategoryAverage {
  const CategoryAverage({
    required this.key,
    required this.name,
    required this.minor,
  });

  /// The category id, or [uncategorisedKey].
  final String key;
  final String name;
  final int minor;
}

/// A running commitment that could be paused.
class SimCommitment {
  const SimCommitment({
    required this.id,
    required this.name,
    required this.monthlyMinor,
  });

  final String id;
  final String name;

  /// What it costs in an average month (weekly and yearly ones averaged).
  final int monthlyMinor;
}

/// A savings goal that is not yet reached.
class SimGoal {
  const SimGoal({
    required this.id,
    required this.name,
    required this.remainingMinor,
    required this.paceMinorPerMonth,
  });

  final String id;
  final String name;
  final int remainingMinor;

  /// What has been going in each month so far.
  final int paceMinorPerMonth;
}

/// The real figures a simulation starts from.
class SimBaseline {
  const SimBaseline({
    required this.currencyCode,
    required this.monthsOfData,
    required this.incomeMinor,
    required this.categories,
    required this.startBalanceMinor,
    this.commitments = const [],
    this.goals = const [],
  });

  final String currencyCode;

  /// How many of the last three full months had any transactions.
  final int monthsOfData;

  /// Average income a month.
  final int incomeMinor;

  /// Average spending a month, by category, largest first.
  final List<CategoryAverage> categories;

  /// What the accounts in [currencyCode] hold today.
  final int startBalanceMinor;

  /// Active commitments in [currencyCode], for pausing.
  final List<SimCommitment> commitments;

  /// Goals still being saved for, in [currencyCode].
  final List<SimGoal> goals;

  SimBaseline withExtras({
    required List<SimCommitment> commitments,
    required List<SimGoal> goals,
  }) => SimBaseline(
    currencyCode: currencyCode,
    monthsOfData: monthsOfData,
    incomeMinor: incomeMinor,
    categories: categories,
    startBalanceMinor: startBalanceMinor,
    commitments: commitments,
    goals: goals,
  );

  int get expenseMinor => categories.fold(0, (sum, c) => sum + c.minor);
  int get surplusMinor => incomeMinor - expenseMinor;
  bool get hasData => monthsOfData > 0;
}

/// One simulated month.
class SimMonth {
  const SimMonth({
    required this.month,
    required this.incomeMinor,
    required this.expenseMinor,
    required this.balanceMinor,
  });

  /// 1 is the month after the current one.
  final int month;
  final int incomeMinor;
  final int expenseMinor;
  final int balanceMinor;

  int get netMinor => incomeMinor - expenseMinor;
}

/// The plain path and the path with the changes applied.
class SimResult {
  const SimResult({required this.plain, required this.changed});

  final List<SimMonth> plain;
  final List<SimMonth> changed;

  int get months => plain.length;

  int _average(List<SimMonth> list) => list.isEmpty
      ? 0
      : (list.fold(0, (sum, m) => sum + m.netMinor) / list.length).round();

  int get plainAverageNetMinor => _average(plain);
  int get changedAverageNetMinor => _average(changed);

  /// How much more is kept in an average month with the changes.
  int get monthlyDifferenceMinor =>
      changedAverageNetMinor - plainAverageNetMinor;

  /// The balance gap at the end.
  int get finalDifferenceMinor =>
      changed.isEmpty ? 0 : changed.last.balanceMinor - plain.last.balanceMinor;

  /// The first month the balance drops below zero, or null.
  int? firstNegativeMonth(List<SimMonth> path) {
    for (final month in path) {
      if (month.balanceMinor < 0) return month.month;
    }
    return null;
  }
}
