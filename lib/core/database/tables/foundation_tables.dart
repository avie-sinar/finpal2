// ignore_for_file: recursive_getters

import 'package:drift/drift.dart';
import 'package:finance_planner/core/database/tables/common.dart';

class Profiles extends Table with SyncColumns {
  TextColumn get name => text()();
  TextColumn get currencyCode => text().withDefault(const Constant('MYR'))();
  TextColumn get locale => text().withDefault(const Constant('en_MY'))();

  @override
  Set<Column> get primaryKey => {id};
}

/// Registry of every file the app stores. Records elsewhere refer to files
/// by id, never by path.
class AppFiles extends Table with SyncColumns {
  /// Path relative to the app documents directory.
  TextColumn get relativePath => text()();
  TextColumn get mimeType => text()();
  IntColumn get sizeBytes =>
      integer().check(sizeBytes.isBiggerOrEqualValue(0))();
  TextColumn get sha256 => text()();

  /// original, page, thumbnail, category_icon
  TextColumn get role => text().check(
        role.isIn(const ['original', 'page', 'thumbnail', 'category_icon']),
      )();

  @override
  Set<Column> get primaryKey => {id};
}

class Accounts extends Table with SyncColumns {
  TextColumn get name => text().withLength(min: 1, max: 80)();
  TextColumn get accountType => text().check(
        accountType.isIn(
          const ['cash', 'bank', 'ewallet', 'card', 'savings'],
        ),
      )();
  IntColumn get openingBalanceMinor =>
      integer().withDefault(const Constant(0))();
  TextColumn get currencyCode => text().withDefault(const Constant('MYR'))();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
  BoolColumn get isArchived => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}

class Categories extends Table with SyncColumns {
  TextColumn get name => text().withLength(min: 1, max: 80)();
  TextColumn get kind => text().check(
        kind.isIn(const ['income', 'expense', 'commitment']),
      )();
  TextColumn get parentId => text()
      .nullable()
      .references(Categories, #id, onDelete: KeyAction.restrict)();
  IntColumn get colorValue => integer().nullable()();
  TextColumn get iconKey => text().nullable()();
  TextColumn get iconFileId => text()
      .nullable()
      .references(AppFiles, #id, onDelete: KeyAction.restrict)();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
  BoolColumn get isDefault => boolean().withDefault(const Constant(false))();

  /// The category preselected for new transactions of this kind.
  BoolColumn get isDefaultForNew =>
      boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};

  // Declared explicitly so SQLite enforces them (see ADR 0001).
  @override
  List<String> get customConstraints => const [
        'FOREIGN KEY (parent_id) REFERENCES categories (id) ON DELETE RESTRICT',
        'FOREIGN KEY (icon_file_id) REFERENCES app_files (id) ON DELETE RESTRICT',
      ];
}
