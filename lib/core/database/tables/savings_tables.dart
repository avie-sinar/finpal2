// Drift's check(column...) pattern reads the getter being defined; the
// generator handles it, the analyzer just can't tell.
// ignore_for_file: recursive_getters

import 'package:drift/drift.dart';
import 'package:finance_planner/core/database/tables/common.dart';

/// Something the person is saving up for. Progress is the starting amount
/// plus the deposits (and minus the withdrawals) they record; it never
/// touches account balances.
class SavingsGoals extends Table with SyncColumns {
  TextColumn get name => text().check(name.length.isBetweenValues(1, 60))();
  IntColumn get targetMinor =>
      integer().check(targetMinor.isBiggerThanValue(0))();
  TextColumn get currencyCode => text().withDefault(const Constant('MYR'))();

  /// `YYYY-MM-DD`, or null for a goal without a deadline.
  TextColumn get targetDate => text().nullable()();

  /// What was already saved when the goal was made.
  IntColumn get startMinor => integer()
      .withDefault(const Constant(0))
      .check(startMinor.isBiggerOrEqualValue(0))();

  /// Expected return, % a year (0 for money that earns nothing).
  RealColumn get returnPct => real().withDefault(const Constant(0))();
  TextColumn get iconKey => text().withDefault(const Constant('savings'))();
  IntColumn get colorValue => integer().nullable()();
  TextColumn get note => text().nullable()();
  BoolColumn get isArchived => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}

/// A deposit (positive) or withdrawal (negative) on a goal.
class SavingsGoalEntries extends Table with SyncColumns {
  TextColumn get goalId =>
      text().references(SavingsGoals, #id, onDelete: KeyAction.cascade)();
  IntColumn get amountMinor => integer().check(amountMinor.equals(0).not())();

  /// `YYYY-MM-DD`.
  TextColumn get entryDate => text()();
  TextColumn get note => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}
