import 'package:drift_flutter/drift_flutter.dart';
import 'package:finance_planner/core/database/app_database.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The single app database. Tests override this with an in-memory database.
final appDatabaseProvider = Provider<AppDatabase>((ref) {
  final database = AppDatabase(
    driftDatabase(
      name: 'finance_planner',
      // Set when the connection is created, before any transaction can
      // start (the PRAGMA is a no-op inside one).
      native: DriftNativeOptions(
        setup: (raw) => raw.execute('PRAGMA foreign_keys = ON'),
      ),
    ),
  );
  ref.onDispose(database.close);
  return database;
});
