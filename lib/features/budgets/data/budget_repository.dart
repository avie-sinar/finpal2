import 'package:drift/drift.dart';
import 'package:finance_planner/core/database/app_database.dart';
import 'package:finance_planner/core/database/database_provider.dart';
import 'package:finance_planner/core/database/tables/common.dart';
import 'package:finance_planner/core/dates/local_date.dart';
import 'package:finance_planner/core/errors/result.dart';
import 'package:finance_planner/features/budgets/domain/budget_calculator.dart';
import 'package:finance_planner/features/foundation/data/profile_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// What the UI needs to draw a category next to its budget line.
class BudgetCategoryLabel {
  const BudgetCategoryLabel({
    required this.name,
    this.colorValue,
    this.iconKey,
  });

  final String name;
  final int? colorValue;
  final String? iconKey;
}

/// One month of budgets with its spending.
class BudgetMonthView {
  const BudgetMonthView({
    required this.month,
    required this.currencyCode,
    required this.data,
    required this.labels,
    required this.recurring,
    required this.overrides,
  });

  final DateTime month;
  final String currencyCode;
  final BudgetMonth data;
  final Map<String, BudgetCategoryLabel> labels;

  /// The usual limits, and this month's own limits, as stored.
  final Map<String, int> recurring;
  final Map<String, int> overrides;
}

/// Budget limits per category: recurring ones, and per-month overrides.
///
/// Storage: a budget row with `month IS NULL` holds the recurring limits; a
/// row with `month = 'YYYY-MM'` holds that month's own limits. Spending is
/// always computed from transactions, in the default currency.
class BudgetRepository {
  BudgetRepository(this._db, this._profiles);

  final AppDatabase _db;
  final ProfileRepository _profiles;

  static String monthKey(DateTime month) =>
      '${month.year.toString().padLeft(4, '0')}-'
      '${month.month.toString().padLeft(2, '0')}';

  // ---------------------------------------------------------------- reading

  Stream<BudgetMonthView> watchMonth(DateTime month) => _db
      .customSelect(
        'SELECT 1 AS budget_month',
        readsFrom: {
          _db.budgets,
          _db.budgetCategories,
          _db.transactions,
          _db.categories,
        },
      )
      .watch()
      .asyncMap((_) => getMonth(month));

  Future<BudgetMonthView> getMonth(DateTime month) async {
    final first = firstOfMonth(month);
    final currency = await _profiles.defaultCurrency();

    final limitRows = await _db
        .customSelect(
          'SELECT b.month AS month, bc.category_id AS category_id, '
          'bc.limit_minor AS limit_minor FROM budget_categories bc '
          'JOIN budgets b ON b.id = bc.budget_id '
          'WHERE bc.deleted_at IS NULL AND b.deleted_at IS NULL '
          'AND (b.month IS NULL OR b.month = ?)',
          variables: [Variable.withString(monthKey(first))],
        )
        .get();
    final recurring = <String, int>{};
    final overrides = <String, int>{};
    for (final row in limitRows) {
      final target = row.readNullable<String>('month') == null
          ? recurring
          : overrides;
      target[row.read<String>('category_id')] = row.read<int>('limit_minor');
    }

    final spentRows = await _db
        .customSelect(
          'SELECT category_id, SUM(base_amount_minor) AS total '
          'FROM transactions '
          "WHERE deleted_at IS NULL AND tx_type = 'expense' "
          'AND occurred_on >= ? AND occurred_on < ? GROUP BY category_id',
          variables: [
            Variable.withString(formatIsoDate(first)),
            Variable.withString(formatIsoDate(firstOfNextMonth(first))),
          ],
        )
        .get();
    final spent = <String, int>{};
    var uncategorised = 0;
    for (final row in spentRows) {
      final id = row.readNullable<String>('category_id');
      final total = row.read<int>('total');
      if (id == null) {
        uncategorised += total;
      } else {
        spent[id] = total;
      }
    }

    final categoryRows = await _db
        .customSelect(
          'SELECT id, name, parent_id, color_value, icon_key FROM categories',
        )
        .get();
    final parentOf = <String, String?>{};
    final labels = <String, BudgetCategoryLabel>{};
    for (final row in categoryRows) {
      final id = row.read<String>('id');
      parentOf[id] = row.readNullable<String>('parent_id');
      labels[id] = BudgetCategoryLabel(
        name: row.read<String>('name'),
        colorValue: row.readNullable<int>('color_value'),
        iconKey: row.readNullable<String>('icon_key'),
      );
    }

    return BudgetMonthView(
      month: first,
      currencyCode: currency,
      data: buildBudgetMonth(
        recurring: recurring,
        overrides: overrides,
        spentByCategory: spent,
        parentOf: parentOf,
        uncategorisedMinor: uncategorised,
      ),
      labels: labels,
      recurring: recurring,
      overrides: overrides,
    );
  }

  // --------------------------------------------------------------- changing

  /// Sets the limit for a category: the recurring one when [month] is null,
  /// otherwise this month's own limit. Setting again replaces the value.
  Future<Result<void>> setLimit({
    required String categoryId,
    required int limitMinor,
    DateTime? month,
  }) async {
    if (limitMinor < 0) {
      return const Result.err(ValidationFailure('A limit cannot be negative'));
    }
    final category = await _db
        .customSelect(
          'SELECT kind FROM categories WHERE id = ? AND deleted_at IS NULL',
          variables: [Variable.withString(categoryId)],
        )
        .getSingleOrNull();
    if (category == null) {
      return const Result.err(
        NotFoundFailure('That category no longer exists'),
      );
    }
    if (category.read<String>('kind') == 'income') {
      return const Result.err(
        ValidationFailure('Budgets are for spending categories'),
      );
    }
    await _db.transaction(() async {
      final budgetId = await _budgetId(month, create: true);
      final now = nowUtcMillis();
      final existing = await _db
          .customSelect(
            'SELECT id FROM budget_categories '
            'WHERE budget_id = ? AND category_id = ? AND deleted_at IS NULL',
            variables: [
              Variable.withString(budgetId!),
              Variable.withString(categoryId),
            ],
          )
          .getSingleOrNull();
      if (existing == null) {
        await _db
            .into(_db.budgetCategories)
            .insert(
              BudgetCategoriesCompanion.insert(
                budgetId: budgetId,
                categoryId: categoryId,
                limitMinor: limitMinor,
              ),
            );
      } else {
        await _db.customUpdate(
          'UPDATE budget_categories SET limit_minor = ?, updated_at = ?, '
          'rev = rev + 1 WHERE id = ?',
          variables: [
            Variable.withInt(limitMinor),
            Variable.withInt(now),
            Variable.withString(existing.read<String>('id')),
          ],
          updates: {_db.budgetCategories},
        );
      }
    });
    return const Result.ok(null);
  }

  /// Removes a limit. For a month this returns the category to its recurring
  /// limit (if any); without a month it removes the recurring limit.
  Future<void> removeLimit({
    required String categoryId,
    DateTime? month,
  }) async {
    final budgetId = await _budgetId(month, create: false);
    if (budgetId == null) return;
    final now = nowUtcMillis();
    await _db.customUpdate(
      'UPDATE budget_categories SET deleted_at = ?, updated_at = ?, '
      'rev = rev + 1 WHERE budget_id = ? AND category_id = ? '
      'AND deleted_at IS NULL',
      variables: [
        Variable.withInt(now),
        Variable.withInt(now),
        Variable.withString(budgetId),
        Variable.withString(categoryId),
      ],
      updates: {_db.budgetCategories},
    );
  }

  /// The budget row for [month] (null means the recurring one).
  Future<String?> _budgetId(DateTime? month, {required bool create}) async {
    final key = month == null ? null : monthKey(month);
    final row = await _db
        .customSelect(
          key == null
              ? 'SELECT id FROM budgets WHERE month IS NULL AND deleted_at IS NULL'
              : 'SELECT id FROM budgets WHERE month = ? AND deleted_at IS NULL',
          variables: [if (key != null) Variable.withString(key)],
        )
        .get();
    if (row.isNotEmpty) return row.first.read<String>('id');
    if (!create) return null;
    final id = newId();
    await _db
        .into(_db.budgets)
        .insert(
          BudgetsCompanion.insert(
            id: Value(id),
            name: key == null ? 'Recurring budget' : 'Budget $key',
            month: Value(key),
          ),
        );
    return id;
  }
}

final budgetRepositoryProvider = Provider<BudgetRepository>(
  (ref) => BudgetRepository(
    ref.watch(appDatabaseProvider),
    ref.watch(profileRepositoryProvider),
  ),
);

/// The month the budget screen is showing; defaults to the current month.
class BudgetMonthNotifier extends Notifier<DateTime> {
  @override
  DateTime build() => firstOfMonth(DateTime.now());

  void set(DateTime month) => state = firstOfMonth(month);

  void previous() => state = DateTime(state.year, state.month - 1);

  void next() => state = DateTime(state.year, state.month + 1);
}

final budgetMonthProvider = NotifierProvider<BudgetMonthNotifier, DateTime>(
  BudgetMonthNotifier.new,
);

final budgetMonthViewProvider = StreamProvider<BudgetMonthView>((ref) {
  final month = ref.watch(budgetMonthProvider);
  return ref.watch(budgetRepositoryProvider).watchMonth(month);
});

/// The current month's budgets, for the dashboard (independent of the month
/// the budget screen is showing).
final currentBudgetViewProvider = StreamProvider<BudgetMonthView>(
  (ref) => ref.watch(budgetRepositoryProvider).watchMonth(DateTime.now()),
);
