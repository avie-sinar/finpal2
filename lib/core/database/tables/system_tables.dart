// ignore_for_file: recursive_getters

import 'package:drift/drift.dart';
import 'package:finance_planner/core/database/tables/common.dart';

class NotificationSettings extends Table with SyncColumns {
  /// commitment_upcoming, commitment_due, commitment_overdue,
  /// budget_near_limit, budget_exceeded, monthly_summary, backup_reminder
  TextColumn get kind => text()();
  BoolColumn get enabled => boolean().withDefault(const Constant(true))();
  IntColumn get leadDays => integer().withDefault(const Constant(1))();

  /// Local time of day, `HH:mm`.
  TextColumn get timeOfDay => text().withDefault(const Constant('09:00'))();

  @override
  Set<Column> get primaryKey => {id};
}

class ApplicationPreferences extends Table with SyncColumns {
  TextColumn get key => text()();
  TextColumn get valueJson => text()();

  @override
  Set<Column> get primaryKey => {id};
}

class SyncMetadata extends Table with SyncColumns {
  TextColumn get deviceId => text()();
  IntColumn get lastSyncAt => integer().nullable()();
  TextColumn get remoteCursor => text().nullable()();

  /// disconnected | idle | syncing | error | paused_schema
  TextColumn get state => text().withDefault(const Constant('disconnected'))();

  @override
  Set<Column> get primaryKey => {id};
}

/// Append-only record of local changes, the queue for future sync. It is
/// written from Phase 2 onward by repositories; it has no tombstone.
class ChangeLog extends Table {
  TextColumn get id => text().clientDefault(newId)();
  TextColumn get entity => text()();
  TextColumn get entityId => text()();
  TextColumn get op =>
      text().check(op.isIn(const ['insert', 'update', 'delete']))();
  IntColumn get rowRev => integer()();

  /// Encoded hybrid logical clock timestamp.
  TextColumn get hlc => text()();
  TextColumn get payloadJson => text().nullable()();
  IntColumn get createdAt => integer().clientDefault(nowUtcMillis)();
  IntColumn get syncedAt => integer().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

class BackupHistory extends Table {
  TextColumn get id => text().clientDefault(newId)();
  IntColumn get createdAt => integer().clientDefault(nowUtcMillis)();

  /// local | google_drive
  TextColumn get location => text()();
  IntColumn get sizeBytes => integer()();
  IntColumn get schemaVersion => integer()();

  /// ok | failed
  TextColumn get status => text()();

  @override
  Set<Column> get primaryKey => {id};
}
