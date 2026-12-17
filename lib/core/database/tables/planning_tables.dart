// ignore_for_file: recursive_getters

import 'package:drift/drift.dart';
import 'package:finance_planner/core/database/tables/common.dart';
import 'package:finance_planner/core/database/tables/foundation_tables.dart';

class Budgets extends Table with SyncColumns {
  TextColumn get name => text()();
  TextColumn get periodType => text().withDefault(const Constant('monthly'))();

  /// `YYYY-MM`; null for a recurring budget that applies to every month.
  TextColumn get month => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

class BudgetCategories extends Table with SyncColumns {
  TextColumn get budgetId =>
      text().references(Budgets, #id, onDelete: KeyAction.cascade)();
  TextColumn get categoryId =>
      text().references(Categories, #id, onDelete: KeyAction.restrict)();
  IntColumn get limitMinor =>
      integer().check(limitMinor.isBiggerOrEqualValue(0))();

  @override
  Set<Column> get primaryKey => {id};

  // Declared explicitly so SQLite enforces them (see ADR 0001).
  @override
  List<String> get customConstraints => const [
        'FOREIGN KEY (budget_id) REFERENCES budgets (id) ON DELETE CASCADE',
        'FOREIGN KEY (category_id) REFERENCES categories (id) ON DELETE RESTRICT',
      ];
}

/// Planned figures only. Actuals are always computed from transactions.
class MonthlyPlans extends Table with SyncColumns {
  /// `YYYY-MM`
  TextColumn get month => text()();
  IntColumn get salaryMinor => integer().withDefault(const Constant(0))();
  IntColumn get extraIncomeMinor => integer().withDefault(const Constant(0))();
  IntColumn get savingsTargetMinor =>
      integer().withDefault(const Constant(0))();
  IntColumn get investmentTargetMinor =>
      integer().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {id};
}

class PlannedExpenses extends Table with SyncColumns {
  TextColumn get planId =>
      text().references(MonthlyPlans, #id, onDelete: KeyAction.cascade)();
  TextColumn get categoryId => text()
      .nullable()
      .references(Categories, #id, onDelete: KeyAction.restrict)();
  TextColumn get name => text()();
  IntColumn get amountMinor =>
      integer().check(amountMinor.isBiggerOrEqualValue(0))();

  @override
  Set<Column> get primaryKey => {id};

  // Declared explicitly so SQLite enforces them (see ADR 0001).
  @override
  List<String> get customConstraints => const [
        'FOREIGN KEY (plan_id) REFERENCES monthly_plans (id) ON DELETE CASCADE',
        'FOREIGN KEY (category_id) REFERENCES categories (id) ON DELETE RESTRICT',
      ];
}
