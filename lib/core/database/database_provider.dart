import 'package:drift_flutter/drift_flutter.dart';
import 'package:finance_planner/core/database/app_database.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The single app database. Tests override this with an in-memory database.
final appDatabaseProvider = Provider<AppDatabase>((ref) {
  final database = AppDatabase(driftDatabase(name: 'finance_planner'));
  ref.onDispose(database.close);
  return database;
});
