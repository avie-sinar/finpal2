import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

const Uuid _uuid = Uuid();

int nowUtcMillis() => DateTime.now().toUtc().millisecondsSinceEpoch;

String newId() => _uuid.v7();

/// Columns shared by every synchronisable table.
///
/// * `id` is a UUID v7, so ids are unique across devices and roughly ordered.
/// * Timestamps are UTC epoch milliseconds.
/// * `deletedAt` is a tombstone; rows are soft-deleted so sync and history
///   keep working. Uniqueness rules therefore use partial indexes
///   (see `custom_indexes.dart`).
/// * `rev` is bumped by repositories on every update.
///
/// Each table must still declare `primaryKey => {id}` itself.
mixin SyncColumns on Table {
  TextColumn get id => text().clientDefault(newId)();
  IntColumn get createdAt => integer().clientDefault(nowUtcMillis)();
  IntColumn get updatedAt => integer().clientDefault(nowUtcMillis)();
  IntColumn get deletedAt => integer().nullable()();
  IntColumn get rev => integer().withDefault(const Constant(1))();
}
