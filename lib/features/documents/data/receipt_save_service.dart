import 'package:finance_planner/core/errors/result.dart';
import 'package:finance_planner/features/documents/data/document_repository.dart';
import 'package:finance_planner/features/documents/data/file_store.dart';
import 'package:finance_planner/features/documents/domain/document_models.dart';
import 'package:finance_planner/features/transactions/data/transaction_repository.dart';
import 'package:finance_planner/features/transactions/domain/transaction_input.dart';

class SavedReceipt {
  const SavedReceipt({required this.document, this.transactionId});

  final LedgerDocument document;

  /// Null when only the document was saved.
  final String? transactionId;
}

/// Saves a confirmed receipt as a document and, optionally, an expense.
///
/// Two repositories, two database transactions, so atomicity is kept by
/// compensation: the transaction is created first; if the document then
/// cannot be saved, the transaction is deleted again, so a failure never
/// leaves an expense without its receipt. Staged files are kept on failure
/// so the user can correct the input and retry.
class ReceiptSaveService {
  ReceiptSaveService(this._transactions, this._documents);

  final TransactionRepository _transactions;
  final DocumentRepository _documents;

  Future<Result<SavedReceipt>> save({
    required DocumentInput document,
    required List<StagedFile> pages,
    List<StagedFile?>? originals,
    TransactionInput? transaction,
  }) async {
    String? transactionId;
    if (transaction != null) {
      final created = await _transactions.create(transaction);
      switch (created) {
        case Err<String>(:final failure):
          return Result.err(failure);
        case Ok<String>(:final value):
          transactionId = value;
      }
    }

    final saved = await _documents.create(
      document,
      pages,
      originals: originals,
      transactionId: transactionId,
      discardOnFailure: false,
    );
    switch (saved) {
      case Ok<LedgerDocument>(:final value):
        return Result.ok(
          SavedReceipt(document: value, transactionId: transactionId),
        );
      case Err<LedgerDocument>(:final failure):
        if (transactionId != null) {
          await _transactions.softDelete(transactionId);
        }
        return Result.err(failure);
    }
  }
}
