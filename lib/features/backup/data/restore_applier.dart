import 'package:finance_planner/features/backup/data/restore_swap.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Puts a prepared restore (already staged and marked pending) in place.
/// An interface so tests need no database or app.
abstract interface class RestoreApplier {
  /// Returns what happened; the earlier data is back in place unless it says
  /// `applied`.
  Future<RestoreOutcome?> apply();
}

/// Gets a prepared restore ready. The data itself is replaced the next time
/// the app starts, before the database is opened (the database cannot be
/// closed safely while the app is running), so this returns `null`: the
/// restore is still pending and nothing at all has changed yet.
class LiveRestoreApplier implements RestoreApplier {
  LiveRestoreApplier(Ref ref);

  @override
  Future<RestoreOutcome?> apply() async => null;
}
