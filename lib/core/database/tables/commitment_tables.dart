// Drift's check(column...) pattern reads the getter being defined; the
// generator handles it, the analyzer just can't tell.
// ignore_for_file: recursive_getters

import 'package:drift/drift.dart';
import 'package:finance_planner/core/database/tables/common.dart';
import 'package:finance_planner/core/database/tables/document_tables.dart';
import 'package:finance_planner/core/database/tables/foundation_tables.dart';
import 'package:finance_planner/core/database/tables/transaction_tables.dart';

class RecurrenceRules extends Table with SyncColumns {
  /// one_time | daily | weekly | monthly | yearly
  TextColumn get baseUnit => text().check(
        baseUnit.isIn(
          const ['one_time', 'daily', 'weekly', 'monthly', 'yearly'],
        ),
      )();

  /// Every N base units (biweekly = weekly x 2, quarterly = monthly x 3).
  IntColumn get intervalCount => integer()
      .withDefault(const Constant(1))
      .check(intervalCount.isBiggerOrEqualValue(1))();
  IntColumn get byMonthDay => integer().nullable()();
  IntColumn get byWeekday => integer().nullable()();
  IntColumn get occurrenceCount => integer().nullable()();
  TextColumn get untilDate => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

class Commitments extends Table with SyncColumns {
  TextColumn get name => text().withLength(min: 1, max: 120)();
  TextColumn get categoryId => text()
      .nullable()
      .references(Categories, #id, onDelete: KeyAction.restrict)();
  TextColumn get description => text().nullable()();
  IntColumn get expectedAmountMinor =>
      integer().check(expectedAmountMinor.isBiggerOrEqualValue(0))();
  TextColumn get currencyCode => text().withDefault(const Constant('MYR'))();

  /// Presentation label: one_time, weekly, biweekly, monthly, quarterly,
  /// half_yearly, yearly, custom. The rule below is what actually drives
  /// schedule generation.
  TextColumn get frequency => text()();
  TextColumn get recurrenceRuleId => text()
      .nullable()
      .references(RecurrenceRules, #id, onDelete: KeyAction.restrict)();
  TextColumn get startDate => text()();
  TextColumn get endDate => text().nullable()();
  IntColumn get dueDay => integer().nullable()();
  TextColumn get accountId => text()
      .nullable()
      .references(Accounts, #id, onDelete: KeyAction.restrict)();
  TextColumn get provider => text().nullable()();
  TextColumn get paymentMethod => text().nullable()();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
  TextColumn get reminderJson => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};

  // Declared explicitly so SQLite enforces them (see ADR 0001).
  @override
  List<String> get customConstraints => const [
        'FOREIGN KEY (category_id) REFERENCES categories (id) ON DELETE RESTRICT',
        'FOREIGN KEY (recurrence_rule_id) REFERENCES recurrence_rules (id) ON DELETE RESTRICT',
        'FOREIGN KEY (account_id) REFERENCES accounts (id) ON DELETE RESTRICT',
      ];
}

class CommitmentSchedules extends Table with SyncColumns {
  TextColumn get commitmentId =>
      text().references(Commitments, #id, onDelete: KeyAction.cascade)();

  /// Local calendar day, `YYYY-MM-DD`.
  TextColumn get dueDate => text()();
  IntColumn get expectedAmountMinor =>
      integer().check(expectedAmountMinor.isBiggerOrEqualValue(0))();

  /// The only stored status. Paid, partial, due today and overdue are
  /// derived from payments and today's date.
  BoolColumn get skipped => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};

  // Declared explicitly so SQLite enforces them (see ADR 0001).
  @override
  List<String> get customConstraints => const [
        'FOREIGN KEY (commitment_id) REFERENCES commitments (id) ON DELETE CASCADE',
      ];
}

class CommitmentPayments extends Table with SyncColumns {
  TextColumn get scheduleId => text()
      .references(CommitmentSchedules, #id, onDelete: KeyAction.restrict)();
  TextColumn get paidOn => text()();
  IntColumn get amountMinor =>
      integer().check(amountMinor.isBiggerThanValue(0))();

  /// The expense transaction this payment created. One payment per
  /// transaction, enforced by a partial unique index.
  TextColumn get transactionId =>
      text().references(Transactions, #id, onDelete: KeyAction.restrict)();

  @override
  Set<Column> get primaryKey => {id};

  // Declared explicitly so SQLite enforces them (see ADR 0001).
  @override
  List<String> get customConstraints => const [
        'FOREIGN KEY (schedule_id) REFERENCES commitment_schedules (id) ON DELETE RESTRICT',
        'FOREIGN KEY (transaction_id) REFERENCES transactions (id) ON DELETE RESTRICT',
      ];
}

class CommitmentDocuments extends Table with SyncColumns {
  TextColumn get commitmentId =>
      text().references(Commitments, #id, onDelete: KeyAction.cascade)();
  TextColumn get documentId =>
      text().references(Documents, #id, onDelete: KeyAction.cascade)();

  @override
  Set<Column> get primaryKey => {id};

  // Declared explicitly so SQLite enforces them (see ADR 0001).
  @override
  List<String> get customConstraints => const [
        'FOREIGN KEY (commitment_id) REFERENCES commitments (id) ON DELETE CASCADE',
        'FOREIGN KEY (document_id) REFERENCES documents (id) ON DELETE CASCADE',
      ];
}
