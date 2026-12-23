import 'dart:async';

import 'package:drift/drift.dart';
import 'package:finance_planner/core/database/app_database.dart';
import 'package:finance_planner/core/database/database_provider.dart';
import 'package:finance_planner/core/database/tables/common.dart';
import 'package:finance_planner/core/dates/local_date.dart';
import 'package:finance_planner/features/budgets/data/budget_repository.dart';
import 'package:finance_planner/features/budgets/domain/budget_alerts.dart';
import 'package:finance_planner/features/budgets/domain/budget_calculator.dart';
import 'package:finance_planner/features/reminders/data/notification_settings_repository.dart';
import 'package:finance_planner/features/reminders/data/reminder_scheduler.dart';
import 'package:finance_planner/features/reminders/domain/reminder_models.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Remembers which budget alerts were already shown, so each category and
/// level alerts once per month. Stored in `application_preferences` under
/// `budget_alert:YYYY-MM:<categoryId>` with `"near"` or `"over"`.
class BudgetAlertStore {
  BudgetAlertStore(this._db);

  final AppDatabase _db;

  static String _prefix(String month) => 'budget_alert:$month:';

  Future<Map<String, BudgetStatus>> sentFor(String month) async {
    final prefix = _prefix(month);
    final rows = await _db
        .customSelect(
          'SELECT "key", value_json FROM application_preferences '
          'WHERE deleted_at IS NULL AND substr("key", 1, ?) = ?',
          variables: [
            Variable.withInt(prefix.length),
            Variable.withString(prefix),
          ],
        )
        .get();
    final result = <String, BudgetStatus>{};
    for (final row in rows) {
      final categoryId = row.read<String>('key').substring(prefix.length);
      final status = switch (row.read<String>('value_json')) {
        '"over"' => BudgetStatus.over,
        '"near"' => BudgetStatus.near,
        _ => null,
      };
      if (status != null) result[categoryId] = status;
    }
    return result;
  }

  Future<void> markSent(
    String month,
    String categoryId,
    BudgetStatus status,
  ) async {
    final key = '${_prefix(month)}$categoryId';
    final value = '"${status.name}"';
    final existing = await _db
        .customSelect(
          'SELECT id FROM application_preferences '
          'WHERE "key" = ? AND deleted_at IS NULL',
          variables: [Variable.withString(key)],
        )
        .getSingleOrNull();
    if (existing == null) {
      await _db
          .into(_db.applicationPreferences)
          .insert(
            ApplicationPreferencesCompanion.insert(key: key, valueJson: value),
          );
    } else {
      await _db.customUpdate(
        'UPDATE application_preferences SET value_json = ?, updated_at = ?, '
        'rev = rev + 1 WHERE id = ?',
        variables: [
          Variable.withString(value),
          Variable.withInt(nowUtcMillis()),
          Variable.withString(existing.read<String>('id')),
        ],
        updates: {_db.applicationPreferences},
      );
    }
  }
}

/// Shows an alert when spending in a budgeted category reaches 80% of its
/// limit or passes it. Runs while the app is running, right after the change
/// that crossed the line. Never throws.
class BudgetAlertService {
  BudgetAlertService({
    required BudgetRepository budgets,
    required NotificationSettingsRepository settings,
    required BudgetAlertStore store,
    required ReminderScheduler scheduler,
    DateTime Function()? clock,
  }) : _budgets = budgets,
       _settings = settings,
       _store = store,
       _scheduler = scheduler,
       _clock = clock ?? DateTime.now;

  final BudgetRepository _budgets;
  final NotificationSettingsRepository _settings;
  final BudgetAlertStore _store;
  final ReminderScheduler _scheduler;
  final DateTime Function() _clock;

  Future<void>? _running;
  bool _again = false;

  /// Checks now. Calls that arrive during a check merge into one follow-up.
  Future<void> check() {
    final running = _running;
    if (running != null) {
      _again = true;
      return running;
    }
    return _running = _loop();
  }

  Future<void> _loop() async {
    try {
      do {
        _again = false;
        await _checkOnce();
      } while (_again);
    } finally {
      _running = null;
    }
  }

  Future<void> _checkOnce() async {
    try {
      final settings = await _settings.get();
      final near = settings.of(NotificationKind.budgetNearLimit).enabled;
      final over = settings.of(NotificationKind.budgetExceeded).enabled;
      if (!near && !over) return;

      final month = firstOfMonth(_clock());
      final view = await _budgets.getMonth(month);
      final key = BudgetRepository.monthKey(month);
      final alerts = decideBudgetAlerts(
        lines: view.data.lines,
        alreadySent: await _store.sentFor(key),
        nearEnabled: near,
        overEnabled: over,
      );
      if (alerts.isEmpty) return;
      // Without permission nothing can be shown, and the alert must not be
      // marked as sent: it is raised once permission exists.
      if (!await _scheduler.notificationsAllowed()) return;

      for (final alert in alerts) {
        final name = view.labels[alert.categoryId]?.name ?? 'A category';
        final text = budgetAlertText(name, alert.status);
        await _scheduler.showNow(
          id: budgetAlertId(key, alert.categoryId, alert.status),
          title: text.title,
          body: text.body,
          payload: budgetsPayload,
        );
        await _store.markSent(key, alert.categoryId, alert.status);
      }
    } on Object {
      // Intentionally quiet; the next change or start checks again.
    }
  }
}

final budgetAlertServiceProvider = Provider<BudgetAlertService>(
  (ref) => BudgetAlertService(
    budgets: ref.watch(budgetRepositoryProvider),
    settings: ref.watch(notificationSettingsRepositoryProvider),
    store: BudgetAlertStore(ref.watch(appDatabaseProvider)),
    scheduler: ref.watch(reminderSchedulerProvider),
  ),
);

/// Checks (after a short pause) whenever spending, budgets or the alert
/// settings change, and once at start.
final budgetAlertAutoSyncProvider = Provider<void>((ref) {
  final service = ref.watch(budgetAlertServiceProvider);
  Timer? timer;
  void schedule() {
    timer?.cancel();
    timer = Timer(const Duration(seconds: 1), () => unawaited(service.check()));
  }

  ref
    ..listen(currentBudgetViewProvider, (previous, next) => schedule())
    ..listen(reminderSettingsProvider, (previous, next) => schedule())
    ..onDispose(() => timer?.cancel());
  schedule();
});

/// Starts budget alerts after the database is ready. Never throws.
void startBudgetAlerts(Ref ref) {
  try {
    ref.read(budgetAlertAutoSyncProvider);
  } on Object {
    // Alerts are optional; the app works without them.
  }
}
