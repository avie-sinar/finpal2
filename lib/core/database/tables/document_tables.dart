// ignore_for_file: recursive_getters

import 'package:drift/drift.dart';
import 'package:finance_planner/core/database/tables/common.dart';
import 'package:finance_planner/core/database/tables/foundation_tables.dart';
import 'package:finance_planner/core/database/tables/transaction_tables.dart';

class Documents extends Table with SyncColumns {
  TextColumn get kind =>
      text().check(kind.isIn(const ['receipt', 'invoice', 'bill', 'other']))();
  TextColumn get merchant => text().nullable()();
  TextColumn get documentNumber => text().nullable()();

  /// `YYYY-MM-DD` as printed on the document; null when not extracted.
  TextColumn get documentDate => text().nullable()();
  TextColumn get documentTime => text().nullable()();
  TextColumn get currencyCode => text().withDefault(const Constant('MYR'))();
  IntColumn get subtotalMinor => integer().nullable()();
  IntColumn get taxMinor => integer().nullable()();
  IntColumn get totalMinor => integer().nullable()();

  /// none | pending | done | failed | manual
  TextColumn get ocrStatus => text().withDefault(const Constant('none'))();

  /// 0..100, null when OCR was not run.
  IntColumn get ocrConfidence => integer().nullable()();

  /// SHA-256 of the original file, for exact-duplicate detection.
  TextColumn get contentHash => text().nullable()();
  TextColumn get notes => text().nullable()();

  /// Bit set of `DocumentFlag`s (tax, warranty, favourite, ...). One column
  /// so a new flag never needs a schema change.
  IntColumn get flags => integer()
      .withDefault(const Constant(0))
      .check(flags.isBiggerOrEqualValue(0))();

  /// `YYYY-MM-DD`: the last day the warranty / the return policy applies.
  /// Only kept while the matching flag is set.
  TextColumn get warrantyUntil => text().nullable()();
  TextColumn get returnBy => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// A label the user made themselves, to put on documents next to the
/// built-in ones.
class DocumentLabels extends Table with SyncColumns {
  TextColumn get name => text().check(name.length.isBetweenValues(1, 40))();

  @override
  Set<Column> get primaryKey => {id};
}

/// Which labels a document has.
class DocumentLabelLinks extends Table with SyncColumns {
  TextColumn get documentId =>
      text().references(Documents, #id, onDelete: KeyAction.cascade)();
  TextColumn get labelId =>
      text().references(DocumentLabels, #id, onDelete: KeyAction.cascade)();

  @override
  Set<Column> get primaryKey => {id};
}

class DocumentPages extends Table with SyncColumns {
  TextColumn get documentId =>
      text().references(Documents, #id, onDelete: KeyAction.cascade)();
  IntColumn get pageNo => integer()();
  TextColumn get fileId =>
      text().references(AppFiles, #id, onDelete: KeyAction.restrict)();
  TextColumn get thumbnailFileId => text().nullable().references(
    AppFiles,
    #id,
    onDelete: KeyAction.restrict,
  )();

  /// The untouched original when [fileId] is an edited copy (cropped or
  /// rotated); null when [fileId] is itself the original. Added in schema 2.
  /// A column-level constraint, because SQLite cannot add a table-level
  /// foreign key with ALTER TABLE.
  TextColumn get originalFileId => text().nullable().customConstraint(
    'NULL REFERENCES app_files (id) ON DELETE RESTRICT',
  )();

  @override
  Set<Column> get primaryKey => {id};

  // Declared explicitly so SQLite enforces them (see ADR 0001).
  @override
  List<String> get customConstraints => const [
    'FOREIGN KEY (document_id) REFERENCES documents (id) ON DELETE CASCADE',
    'FOREIGN KEY (file_id) REFERENCES app_files (id) ON DELETE RESTRICT',
    'FOREIGN KEY (thumbnail_file_id) REFERENCES app_files (id) ON DELETE RESTRICT',
  ];
}

class TransactionDocuments extends Table with SyncColumns {
  TextColumn get transactionId =>
      text().references(Transactions, #id, onDelete: KeyAction.cascade)();
  TextColumn get documentId =>
      text().references(Documents, #id, onDelete: KeyAction.cascade)();

  @override
  Set<Column> get primaryKey => {id};

  // Declared explicitly so SQLite enforces them (see ADR 0001).
  @override
  List<String> get customConstraints => const [
    'FOREIGN KEY (transaction_id) REFERENCES transactions (id) ON DELETE CASCADE',
    'FOREIGN KEY (document_id) REFERENCES documents (id) ON DELETE CASCADE',
  ];
}
