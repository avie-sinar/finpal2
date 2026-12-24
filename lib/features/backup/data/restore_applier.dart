import 'dart:convert';
import 'dart:io';

import 'package:finance_planner/core/database/database_provider.dart';
import 'package:finance_planner/core/theme/appearance_controller.dart';
import 'package:finance_planner/features/backup/data/backup_startup.dart';
import 'package:finance_planner/features/backup/data/restore_gate.dart';
import 'package:finance_planner/features/backup/data/restore_swap.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

/// Puts a prepared restore (already staged and marked pending) in place.
/// An interface so tests need no database or app.
abstract interface class RestoreApplier {
  /// Returns what happened; the earlier data is back in place unless it says
  /// `applied`.
  Future<RestoreOutcome?> apply();
}

/// The settings kept outside the database that a backup carries and a
/// restore brings back.
const Set<String> restorablePreferenceKeys = {appearancePrefsKey};

/// Replaces the data while the app is running: the app steps aside, the
/// database is closed, the same safe swap as at startup runs (with the same
/// roll-back), and the database is opened again.
class LiveRestoreApplier implements RestoreApplier {
  LiveRestoreApplier(this._ref);

  final Ref _ref;

  @override
  Future<RestoreOutcome?> apply() async {
    final paths = await resolveBackupPaths();
    // Read now: the swap removes the staged folder.
    final settings = await _readSettings(paths);
    final gate = _ref.read(restoreInProgressProvider.notifier)
      ..set(active: true);
    try {
      // Let the screens leave the tree so nothing is reading.
      await WidgetsBinding.instance.endOfFrame;
      await _ref.read(appDatabaseProvider).close();
      final outcome = await applyPendingRestore(paths);
      if (outcome?.status == RestoreStatus.applied && settings != null) {
        await _applySettings(settings);
      }
      return outcome;
    } finally {
      _ref.invalidate(appDatabaseProvider);
      gate.set(active: false);
    }
  }

  Future<Map<String, String>?> _readSettings(BackupPaths paths) async {
    try {
      final file = File(p.join(paths.staged.path, 'preferences.json'));
      if (!await file.exists()) return null;
      final json = jsonDecode(await file.readAsString());
      if (json is! Map<String, Object?>) return null;
      return {
        for (final e in json.entries)
          if (restorablePreferenceKeys.contains(e.key) && e.value is String)
            e.key: e.value! as String,
      };
    } on Object {
      return null;
    }
  }

  Future<void> _applySettings(Map<String, String> settings) async {
    try {
      final prefs = _ref.read(sharedPreferencesProvider);
      for (final e in settings.entries) {
        await prefs.setString(e.key, e.value);
      }
      _ref.invalidate(appearanceProvider);
    } on Object {
      // The theme is a convenience; the data is already restored.
    }
  }
}
