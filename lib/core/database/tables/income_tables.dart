// Drift's check(column...) pattern reads the getter being defined; the
// generator handles it, the analyzer just can't tell.
// ignore_for_file: recursive_getters

import 'package:drift/drift.dart';
import 'package:finance_planner/core/database/tables/commitment_tables.dart';
import 'package:finance_planner/core/database/tables/common.dart';
import 'package:finance_planner/core/database/tables/foundation_tables.dart';
import 'package:finance_planner/core/database/tables/transaction_tables.dart';

/// Money the user expects to receive on a repeating schedule (salary, rent).
/// Kept apart from commitments, which are money owed.
class RecurringIncomes extends Table with SyncColumns {
  TextColumn get name => text().withLength(min: 1, max: 120)();
  TextColumn get categoryId => text().nullable().references(
    Categories,
    #id,
    onDelete: KeyAction.restrict,
  )();
  TextColumn get note => text().nullable()();
  IntColumn get expectedAmountMinor =>
      integer().check(expectedAmountMinor.isBiggerOrEqualValue(0))();
  TextColumn get currencyCode => text().withDefault(const Constant('MYR'))();

  /// Presentation label, same values as commitments.
  TextColumn get frequency => text()();
  TextColumn get recurrenceRuleId => text().nullable().references(
    RecurrenceRules,
    #id,
    onDelete: KeyAction.restrict,
  )();
  TextColumn get startDate => text()();
  TextColumn get endDate => text().nullable()();

  /// The account the money lands in.
  TextColumn get accountId => text().nullable().references(
    Accounts,
    #id,
    onDelete: KeyAction.restrict,
  )();

  /// The Planner counts salary items as salary and the rest as extra income.
  BoolColumn get isSalary => boolean().withDefault(const Constant(false))();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();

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

/// One expected receipt. Received, due and overdue are derived; only
/// `skipped` and the receipt link are stored.
class IncomeSchedules extends Table with SyncColumns {
  TextColumn get incomeId =>
      text().references(RecurringIncomes, #id, onDelete: KeyAction.cascade)();

  /// Local calendar day, `YYYY-MM-DD`.
  TextColumn get dueDate => text()();
  IntColumn get expectedAmountMinor =>
      integer().check(expectedAmountMinor.isBiggerOrEqualValue(0))();
  BoolColumn get skipped => boolean().withDefault(const Constant(false))();

  /// Set together when the money is marked received.
  TextColumn get receivedOn => text().nullable()();
  IntColumn get receivedAmountMinor => integer().nullable()();
  TextColumn get transactionId => text().nullable().references(
    Transactions,
    #id,
    onDelete: KeyAction.restrict,
  )();

  @override
  Set<Column> get primaryKey => {id};

  // Declared explicitly so SQLite enforces them (see ADR 0001).
  @override
  List<String> get customConstraints => const [
    'FOREIGN KEY (income_id) REFERENCES recurring_incomes (id) ON DELETE CASCADE',
    'FOREIGN KEY (transaction_id) REFERENCES transactions (id) ON DELETE RESTRICT',
  ];
}
