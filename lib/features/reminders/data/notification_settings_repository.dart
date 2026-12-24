import 'package:drift/drift.dart';
import 'package:finance_planner/core/database/app_database.dart';
import 'package:finance_planner/core/database/database_provider.dart';
import 'package:finance_planner/core/database/tables/common.dart';
import 'package:finance_planner/core/errors/result.dart';
import 'package:finance_planner/features/reminders/domain/reminder_models.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Reads and saves reminder settings (`notification_settings`, one row per
/// kind). A kind with no saved row uses its default.
class NotificationSettingsRepository {
  NotificationSettingsRepository(this._db);

  final AppDatabase _db;

  Stream<ReminderSettings> watch() => _db
      .customSelect(
        'SELECT kind, enabled, lead_days, time_of_day '
        'FROM notification_settings WHERE deleted_at IS NULL',
        readsFrom: {_db.notificationSettings},
      )
      .watch()
      .map(_fromRows);

  Future<ReminderSettings> get() async {
    final rows = await _db
        .customSelect(
          'SELECT kind, enabled, lead_days, time_of_day '
          'FROM notification_settings WHERE deleted_at IS NULL',
        )
        .get();
    return _fromRows(rows);
  }

  ReminderSettings _fromRows(List<QueryRow> rows) {
    final saved = <KindSetting>[];
    for (final row in rows) {
      final kind = NotificationKind.fromDb(row.read<String>('kind'));
      if (kind == null) continue;
      ReminderTime time;
      try {
        time = ReminderTime.parse(row.read<String>('time_of_day'));
      } on FormatException {
        time = const ReminderTime(9, 0);
      }
      saved.add(
        KindSetting(
          kind: kind,
          enabled: row.read<int>('enabled') == 1,
          leadDays: row.read<int>('lead_days'),
          time: time,
        ),
      );
    }
    return ReminderSettings.defaults().overriddenBy(saved);
  }

  Future<Result<void>> save(KindSetting setting) async {
    if (setting.leadDays < 0 ||
        setting.leadDays > CommitmentReminderPrefs.maxLeadDays) {
      return const Result.err(
        ValidationFailure('Choose between 0 and 30 days before'),
      );
    }
    final existing = await _db
        .customSelect(
          'SELECT id, rev FROM notification_settings '
          'WHERE kind = ? AND deleted_at IS NULL',
          variables: [Variable.withString(setting.kind.dbName)],
        )
        .getSingleOrNull();
    if (existing == null) {
      await _db
          .into(_db.notificationSettings)
          .insert(
            NotificationSettingsCompanion(
              id: Value(newId()),
              kind: Value(setting.kind.dbName),
              enabled: Value(setting.enabled),
              leadDays: Value(setting.leadDays),
              timeOfDay: Value(setting.time.format()),
            ),
          );
    } else {
      await (_db.update(
        _db.notificationSettings,
      )..where((n) => n.id.equals(existing.read<String>('id')))).write(
        NotificationSettingsCompanion(
          enabled: Value(setting.enabled),
          leadDays: Value(setting.leadDays),
          timeOfDay: Value(setting.time.format()),
          updatedAt: Value(nowUtcMillis()),
          rev: Value(existing.read<int>('rev') + 1),
        ),
      );
    }
    return const Result.ok(null);
  }
}

final notificationSettingsRepositoryProvider =
    Provider<NotificationSettingsRepository>(
      (ref) => NotificationSettingsRepository(ref.watch(appDatabaseProvider)),
    );

final reminderSettingsProvider = StreamProvider<ReminderSettings>(
  (ref) => ref.watch(notificationSettingsRepositoryProvider).watch(),
);
