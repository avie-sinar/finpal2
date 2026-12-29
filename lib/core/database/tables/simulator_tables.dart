// Drift's check(column...) pattern reads the getter being defined; the
// generator handles it, the analyzer just can't tell.
// ignore_for_file: recursive_getters

import 'package:drift/drift.dart';
import 'package:finance_planner/core/database/tables/common.dart';

/// A what-if scenario the person saved: the changes they tried, kept as JSON.
/// Only the changes are stored, never results; opening a scenario runs them
/// again against the current figures.
class SimulatorScenarios extends Table with SyncColumns {
  TextColumn get name => text().check(name.length.isBetweenValues(1, 60))();

  /// How many months ahead the scenario looked: 6, 12 or 24.
  IntColumn get months => integer().withDefault(const Constant(12))();
  TextColumn get leversJson => text()();

  @override
  Set<Column> get primaryKey => {id};
}
