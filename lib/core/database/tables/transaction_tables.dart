// ignore_for_file: recursive_getters

import 'package:drift/drift.dart';
import 'package:finance_planner/core/database/tables/common.dart';
import 'package:finance_planner/core/database/tables/foundation_tables.dart';

@DataClassName('TransactionRow')
class Transactions extends Table with SyncColumns {
  TextColumn get title => text()();
  TextColumn get txType => text().check(
        txType.isIn(const ['income', 'expense', 'transfer']),
      )();

  /// Amount in [currencyCode]'s minor units. Stored independently of items.
  IntColumn get amountMinor =>
      integer().check(amountMinor.isBiggerOrEqualValue(0))();
  TextColumn get currencyCode => text().withDefault(const Constant('MYR'))();

  /// Rate to the user's default currency, in millionths (1.0 = 1000000).
  IntColumn get exchangeRateMicro =>
      integer().withDefault(const Constant(1000000)).check(
            exchangeRateMicro.isBiggerThanValue(0),
          )();

  /// Value in the default currency, used by reports and budgets.
  IntColumn get baseAmountMinor =>
      integer().check(baseAmountMinor.isBiggerOrEqualValue(0))();

  /// manual | from_items
  TextColumn get totalMode => text()
      .withDefault(const Constant('manual'))
      .check(totalMode.isIn(const ['manual', 'from_items']))();
  IntColumn get roundingAdjustmentMinor =>
      integer().withDefault(const Constant(0))();

  /// Local calendar day, `YYYY-MM-DD`.
  TextColumn get occurredOn => text()();
  TextColumn get categoryId => text()
      .nullable()
      .references(Categories, #id, onDelete: KeyAction.restrict)();
  TextColumn get accountId => text()
      .nullable()
      .references(Accounts, #id, onDelete: KeyAction.restrict)();
  TextColumn get toAccountId => text()
      .nullable()
      .references(Accounts, #id, onDelete: KeyAction.restrict)();
  TextColumn get paymentMethod => text().nullable()();
  TextColumn get notes => text().nullable()();

  @override
  List<String> get customConstraints => const [
        'FOREIGN KEY (category_id) REFERENCES categories (id) ON DELETE RESTRICT',
        'FOREIGN KEY (account_id) REFERENCES accounts (id) ON DELETE RESTRICT',
        'FOREIGN KEY (to_account_id) REFERENCES accounts (id) ON DELETE RESTRICT',
        // A transfer has a destination account; income and expense do not.
        "CHECK ((tx_type = 'transfer') = (to_account_id IS NOT NULL))",
        // A transfer has no category.
        "CHECK (tx_type <> 'transfer' OR category_id IS NULL)",
      ];

  @override
  Set<Column> get primaryKey => {id};
}

class TransactionItems extends Table with SyncColumns {
  TextColumn get transactionId =>
      text().references(Transactions, #id, onDelete: KeyAction.cascade)();
  IntColumn get position => integer().withDefault(const Constant(0))();
  TextColumn get name => text()();

  /// Quantity in thousandths (2 units = 2000).
  IntColumn get quantityMilli => integer().withDefault(const Constant(1000))();
  IntColumn get unitPriceMinor => integer()();
  IntColumn get discountMinor => integer().withDefault(const Constant(0))();
  IntColumn get totalMinor => integer()();

  /// Null means "inherits the parent transaction's category" in reports.
  TextColumn get categoryId => text()
      .nullable()
      .references(Categories, #id, onDelete: KeyAction.restrict)();
  TextColumn get notes => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};

  // Declared explicitly so SQLite enforces them (see ADR 0001).
  @override
  List<String> get customConstraints => const [
        'FOREIGN KEY (transaction_id) REFERENCES transactions (id) ON DELETE CASCADE',
        'FOREIGN KEY (category_id) REFERENCES categories (id) ON DELETE RESTRICT',
      ];
}
