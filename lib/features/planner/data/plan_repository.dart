import 'package:drift/drift.dart';
import 'package:finance_planner/core/database/app_database.dart';
import 'package:finance_planner/core/database/database_provider.dart';
import 'package:finance_planner/core/database/tables/common.dart';
import 'package:finance_planner/core/dates/local_date.dart';
import 'package:finance_planner/core/errors/result.dart';
import 'package:finance_planner/features/budgets/data/budget_repository.dart';
import 'package:finance_planner/features/commitments/data/commitment_providers.dart';
import 'package:finance_planner/features/commitments/data/commitment_repository.dart';
import 'package:finance_planner/features/foundation/data/profile_repository.dart';
import 'package:finance_planner/features/income/data/income_repository.dart';
import 'package:finance_planner/features/planner/domain/plan_calculator.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// One month's plan with everything needed to show it.
class PlanMonthView {
  const PlanMonthView({
    required this.month,
    required this.currencyCode,
    required this.figures,
    required this.commitments,
    required this.summary,
    required this.actualIncomeMinor,
    required this.actualSpentMinor,
    required this.paidCommitmentsMinor,
    required this.comparison,
  });

  final DateTime month;
  final String currencyCode;
  final PlanFigures figures;

  /// Unpaid commitment due dates in the month.
  final List<PlannedCommitment> commitments;
  final PlanSummary summary;

  /// Computed from transactions in the month (default currency).
  final int actualIncomeMinor;
  final int actualSpentMinor;
  final int paidCommitmentsMinor;
  final PlanVsActual comparison;
}

/// The next few months side by side.
class PlanOutlook {
  const PlanOutlook({required this.currencyCode, required this.rows});

  final String currencyCode;
  final List<PlanOutlookRow> rows;
}

/// The planned figures of a month (`monthly_plans` and `planned_expenses`).
/// Actuals are never stored; they come from transactions.
class PlanRepository {
  PlanRepository(
    this._db,
    this._profiles,
    this._commitments, {
    IncomeRepository? incomes,
  }) : _incomes = incomes;

  final AppDatabase _db;
  final ProfileRepository _profiles;
  final CommitmentRepository _commitments;

  /// When given, a month's expected recurring income replaces the typed
  /// salary and extra income of that month.
  final IncomeRepository? _incomes;

  // ---------------------------------------------------------------- reading

  Stream<PlanMonthView> watchMonth(DateTime month) => _db
      .customSelect(
        'SELECT 1 AS plan_month',
        readsFrom: {
          _db.monthlyPlans,
          _db.plannedExpenses,
          _db.transactions,
          _db.commitments,
          _db.commitmentSchedules,
          _db.commitmentPayments,
          _db.recurringIncomes,
          _db.incomeSchedules,
        },
      )
      .watch()
      .asyncMap((_) => getMonth(month));

  /// [months] months starting at [from], each worked out the way the
  /// Planner works out a single month. Actuals are not part of it.
  Stream<PlanOutlook> watchOutlook(DateTime from, int months) => _db
      .customSelect(
        'SELECT 1 AS plan_outlook',
        readsFrom: {
          _db.monthlyPlans,
          _db.plannedExpenses,
          _db.commitments,
          _db.commitmentSchedules,
          _db.commitmentPayments,
          _db.recurringIncomes,
          _db.incomeSchedules,
        },
      )
      .watch()
      .asyncMap((_) => getOutlook(from, months));

  Future<PlanOutlook> getOutlook(DateTime from, int months) async {
    final first = firstOfMonth(from);
    final currency = await _profiles.defaultCurrency();
    final rows = <PlanOutlookRow>[];
    for (var i = 0; i < months; i++) {
      final month = DateTime(first.year, first.month + i);
      final figures = await _figures(month);
      final commitments = await _commitments.plannedForMonth(month);
      rows.add(
        PlanOutlookRow(
          month: month,
          summary: summarisePlan(figures: figures, commitments: commitments),
        ),
      );
    }
    return PlanOutlook(currencyCode: currency, rows: rows);
  }

  Future<PlanMonthView> getMonth(DateTime month) async {
    final first = firstOfMonth(month);
    final currency = await _profiles.defaultCurrency();
    final figures = await _figures(first);
    final commitments = await _commitments.plannedForMonth(first);
    final summary = summarisePlan(figures: figures, commitments: commitments);
    final paid = await _commitments.paidForMonth(first);
    final totals = await _actuals(first);
    return PlanMonthView(
      month: first,
      currencyCode: currency,
      figures: figures,
      commitments: commitments,
      summary: summary,
      actualIncomeMinor: totals.income,
      actualSpentMinor: totals.spent,
      paidCommitmentsMinor: paid,
      comparison: comparePlan(
        summary: summary,
        paidCommitmentsMinor: paid,
        actualIncomeMinor: totals.income,
        actualSpentMinor: totals.spent,
      ),
    );
  }

  /// The figures shown for [month]: what is stored (or carried), with salary
  /// and extra income taken from the month's recurring income when there is
  /// any. Skipping or changing a due date there is how one month differs.
  Future<PlanFigures> _figures(DateTime month) async {
    final stored = await _storedFigures(month);
    final incomes = _incomes;
    if (incomes == null) return stored;
    final planned = await incomes.plannedForMonth(month);
    final salaryAuto = planned.salaryMinor > 0;
    final extraAuto = planned.extraMinor > 0;
    if (!salaryAuto && !extraAuto) return stored;
    return PlanFigures(
      salaryMinor: salaryAuto ? planned.salaryMinor : stored.salaryMinor,
      extraIncomeMinor: extraAuto
          ? planned.extraMinor
          : stored.extraIncomeMinor,
      savingsTargetMinor: stored.savingsTargetMinor,
      investmentTargetMinor: stored.investmentTargetMinor,
      items: stored.items,
      carriedFrom: stored.carriedFrom,
      salaryFromIncome: salaryAuto,
      extraFromIncome: extraAuto,
      storedSalaryMinor: stored.salaryMinor,
      storedExtraMinor: stored.extraIncomeMinor,
    );
  }

  Future<PlanFigures> _storedFigures(DateTime month) async {
    final plan = await _db
        .customSelect(
          'SELECT id, salary_minor, extra_income_minor, savings_target_minor, '
          'investment_target_minor FROM monthly_plans '
          'WHERE month = ? AND deleted_at IS NULL',
          variables: [Variable.withString(BudgetRepository.monthKey(month))],
        )
        .getSingleOrNull();
    if (plan == null) return _carriedFigures(month);
    final items = await _db
        .customSelect(
          'SELECT id, name, amount_minor, category_id FROM planned_expenses '
          'WHERE plan_id = ? AND deleted_at IS NULL ORDER BY created_at, rowid',
          variables: [Variable.withString(plan.read<String>('id'))],
        )
        .get();
    return PlanFigures(
      salaryMinor: plan.read<int>('salary_minor'),
      extraIncomeMinor: plan.read<int>('extra_income_minor'),
      savingsTargetMinor: plan.read<int>('savings_target_minor'),
      investmentTargetMinor: plan.read<int>('investment_target_minor'),
      items: [
        for (final row in items)
          PlannedItem(
            id: row.read<String>('id'),
            name: row.read<String>('name'),
            amountMinor: row.read<int>('amount_minor'),
            categoryId: row.readNullable<String>('category_id'),
          ),
      ],
    );
  }

  /// A month with no plan starts from the latest earlier month that has
  /// figures, so salary and targets do not have to be typed again each month.
  /// Planned expenses are not carried. Nothing is written.
  Future<PlanFigures> _carriedFigures(DateTime month) async {
    final row = await _db
        .customSelect(
          'SELECT month, salary_minor, extra_income_minor, '
          'savings_target_minor, investment_target_minor FROM monthly_plans '
          'WHERE month < ? AND deleted_at IS NULL AND (salary_minor > 0 '
          'OR extra_income_minor > 0 OR savings_target_minor > 0 '
          'OR investment_target_minor > 0) ORDER BY month DESC LIMIT 1',
          variables: [Variable.withString(BudgetRepository.monthKey(month))],
        )
        .getSingleOrNull();
    if (row == null) return const PlanFigures();
    final key = row.read<String>('month');
    return PlanFigures(
      salaryMinor: row.read<int>('salary_minor'),
      extraIncomeMinor: row.read<int>('extra_income_minor'),
      savingsTargetMinor: row.read<int>('savings_target_minor'),
      investmentTargetMinor: row.read<int>('investment_target_minor'),
      carriedFrom: DateTime(
        int.parse(key.substring(0, 4)),
        int.parse(key.substring(5, 7)),
      ),
    );
  }

  Future<({int income, int spent})> _actuals(DateTime month) async {
    final rows = await _db
        .customSelect(
          'SELECT tx_type, COALESCE(SUM(base_amount_minor), 0) AS total '
          'FROM transactions WHERE deleted_at IS NULL '
          "AND tx_type IN ('income', 'expense') "
          'AND occurred_on >= ? AND occurred_on < ? GROUP BY tx_type',
          variables: [
            Variable.withString(formatIsoDate(month)),
            Variable.withString(formatIsoDate(firstOfNextMonth(month))),
          ],
        )
        .get();
    var income = 0;
    var spent = 0;
    for (final row in rows) {
      if (row.read<String>('tx_type') == 'income') {
        income = row.read<int>('total');
      } else {
        spent = row.read<int>('total');
      }
    }
    return (income: income, spent: spent);
  }

  // --------------------------------------------------------------- changing

  /// Saves the four headline figures of a month, keeping its items.
  Future<Result<void>> saveFigures(
    DateTime month, {
    required int salaryMinor,
    required int extraIncomeMinor,
    required int savingsTargetMinor,
    required int investmentTargetMinor,
  }) async {
    if (salaryMinor < 0 ||
        extraIncomeMinor < 0 ||
        savingsTargetMinor < 0 ||
        investmentTargetMinor < 0) {
      return const Result.err(ValidationFailure('Amounts cannot be negative'));
    }
    await _db.transaction(() async {
      final id = await _planId(month);
      await _db.customUpdate(
        'UPDATE monthly_plans SET salary_minor = ?, extra_income_minor = ?, '
        'savings_target_minor = ?, investment_target_minor = ?, '
        'updated_at = ?, rev = rev + 1 WHERE id = ?',
        variables: [
          Variable.withInt(salaryMinor),
          Variable.withInt(extraIncomeMinor),
          Variable.withInt(savingsTargetMinor),
          Variable.withInt(investmentTargetMinor),
          Variable.withInt(nowUtcMillis()),
          Variable.withString(id),
        ],
        updates: {_db.monthlyPlans},
      );
    });
    return const Result.ok(null);
  }

  /// Adds a planned expense to a month; returns its id.
  Future<Result<String>> addItem(
    DateTime month, {
    required String name,
    required int amountMinor,
    String? categoryId,
  }) async {
    final problem = _checkItem(name, amountMinor);
    if (problem != null) return Result.err(problem);
    final id = newId();
    await _db.transaction(() async {
      final planId = await _planId(month);
      await _db
          .into(_db.plannedExpenses)
          .insert(
            PlannedExpensesCompanion.insert(
              id: Value(id),
              planId: planId,
              name: name.trim(),
              amountMinor: amountMinor,
              categoryId: Value(categoryId),
            ),
          );
    });
    return Result.ok(id);
  }

  Future<Result<void>> updateItem(
    String id, {
    required String name,
    required int amountMinor,
    String? categoryId,
  }) async {
    final problem = _checkItem(name, amountMinor);
    if (problem != null) return Result.err(problem);
    final changed = await _db.customUpdate(
      'UPDATE planned_expenses SET name = ?, amount_minor = ?, '
      'category_id = ?, updated_at = ?, rev = rev + 1 '
      'WHERE id = ? AND deleted_at IS NULL',
      variables: [
        Variable.withString(name.trim()),
        Variable.withInt(amountMinor),
        Variable<String>(categoryId),
        Variable.withInt(nowUtcMillis()),
        Variable.withString(id),
      ],
      updates: {_db.plannedExpenses},
    );
    if (changed == 0) {
      return const Result.err(NotFoundFailure('That item no longer exists'));
    }
    return const Result.ok(null);
  }

  Future<void> deleteItem(String id) {
    final now = nowUtcMillis();
    return _db.customUpdate(
      'UPDATE planned_expenses SET deleted_at = ?, updated_at = ?, '
      'rev = rev + 1 WHERE id = ? AND deleted_at IS NULL',
      variables: [
        Variable.withInt(now),
        Variable.withInt(now),
        Variable.withString(id),
      ],
      updates: {_db.plannedExpenses},
    );
  }

  /// Starts next month from this one: copies the four figures and the planned
  /// items into [to], but only when [to] has no plan yet.
  Future<Result<void>> copyMonth({
    required DateTime from,
    required DateTime to,
  }) async {
    final target = await _db
        .customSelect(
          'SELECT id FROM monthly_plans WHERE month = ? AND deleted_at IS NULL',
          variables: [Variable.withString(BudgetRepository.monthKey(to))],
        )
        .getSingleOrNull();
    if (target != null) {
      return const Result.err(ConflictFailure('That month already has a plan'));
    }
    final source = await _storedFigures(firstOfMonth(from));
    final saved = await saveFigures(
      to,
      salaryMinor: source.salaryMinor,
      extraIncomeMinor: source.extraIncomeMinor,
      savingsTargetMinor: source.savingsTargetMinor,
      investmentTargetMinor: source.investmentTargetMinor,
    );
    if (saved is Err<void>) return saved;
    for (final item in source.items) {
      await addItem(
        to,
        name: item.name,
        amountMinor: item.amountMinor,
        categoryId: item.categoryId,
      );
    }
    return const Result.ok(null);
  }

  static ValidationFailure? _checkItem(String name, int amountMinor) {
    if (name.trim().isEmpty) {
      return const ValidationFailure('Give the item a name');
    }
    if (amountMinor < 0) {
      return const ValidationFailure('Amounts cannot be negative');
    }
    return null;
  }

  /// The plan row for [month], created when missing.
  Future<String> _planId(DateTime month) async {
    final key = BudgetRepository.monthKey(month);
    final row = await _db
        .customSelect(
          'SELECT id FROM monthly_plans WHERE month = ? AND deleted_at IS NULL',
          variables: [Variable.withString(key)],
        )
        .getSingleOrNull();
    if (row != null) return row.read<String>('id');
    final id = newId();
    // The month keeps showing what it was carrying when it gets its own row.
    final start = await _carriedFigures(month);
    await _db
        .into(_db.monthlyPlans)
        .insert(
          MonthlyPlansCompanion.insert(
            id: Value(id),
            month: key,
            salaryMinor: Value(start.salaryMinor),
            extraIncomeMinor: Value(start.extraIncomeMinor),
            savingsTargetMinor: Value(start.savingsTargetMinor),
            investmentTargetMinor: Value(start.investmentTargetMinor),
          ),
        );
    return id;
  }
}

final planRepositoryProvider = Provider<PlanRepository>(
  (ref) => PlanRepository(
    ref.watch(appDatabaseProvider),
    ref.watch(profileRepositoryProvider),
    ref.watch(commitmentRepositoryProvider),
    incomes: ref.watch(incomeRepositoryProvider),
  ),
);

/// The month the planner screen is showing; defaults to the current month.
class PlanMonthNotifier extends Notifier<DateTime> {
  @override
  DateTime build() => firstOfMonth(DateTime.now());

  void previous() => state = DateTime(state.year, state.month - 1);

  void next() => state = DateTime(state.year, state.month + 1);

  void jumpTo(DateTime month) => state = firstOfMonth(month);
}

/// Whether the Planner shows one month or the outlook table.
enum PlannerMode { month, outlook }

class PlannerModeNotifier extends Notifier<PlannerMode> {
  @override
  PlannerMode build() => PlannerMode.month;

  void show(PlannerMode mode) => state = mode;
}

final plannerModeProvider = NotifierProvider<PlannerModeNotifier, PlannerMode>(
  PlannerModeNotifier.new,
);

/// How many months the outlook covers: 3, 6 or 12.
class OutlookMonthsNotifier extends Notifier<int> {
  @override
  int build() => 6;

  void set(int months) => state = months;
}

final outlookMonthsProvider = NotifierProvider<OutlookMonthsNotifier, int>(
  OutlookMonthsNotifier.new,
);

final planOutlookProvider = StreamProvider<PlanOutlook>((ref) {
  final months = ref.watch(outlookMonthsProvider);
  return ref
      .watch(planRepositoryProvider)
      .watchOutlook(firstOfMonth(DateTime.now()), months);
});

final planMonthProvider = NotifierProvider<PlanMonthNotifier, DateTime>(
  PlanMonthNotifier.new,
);

final planMonthViewProvider = StreamProvider<PlanMonthView>((ref) {
  final month = ref.watch(planMonthProvider);
  return ref.watch(planRepositoryProvider).watchMonth(month);
});
