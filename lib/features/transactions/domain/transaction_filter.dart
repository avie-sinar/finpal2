import 'package:finance_planner/core/dates/local_date.dart';
import 'package:finance_planner/features/transactions/domain/ledger_transaction.dart';

/// What the transaction list shows.
class TransactionFilter {
  const TransactionFilter({
    this.query = '',
    this.type,
    this.categoryId,
    this.accountId,
    this.from,
    this.to,
    this.limit = defaultLimit,
  });

  /// The current calendar month, the list's starting view.
  factory TransactionFilter.thisMonth(DateTime now) => TransactionFilter(
        from: firstOfMonth(now),
        to: lastOfMonth(now),
      );

  static const int defaultLimit = 300;

  /// Matched against title, notes, category name and item names.
  final String query;
  final TxType? type;
  final String? categoryId;
  final String? accountId;

  /// Inclusive date bounds; null means unbounded.
  final DateTime? from;
  final DateTime? to;
  final int limit;

  bool get isFiltered =>
      query.trim().isNotEmpty ||
      type != null ||
      categoryId != null ||
      accountId != null;

  TransactionFilter copyWith({
    String? query,
    TxType? type,
    String? categoryId,
    String? accountId,
    DateTime? from,
    DateTime? to,
    int? limit,
    bool clearType = false,
    bool clearCategory = false,
    bool clearAccount = false,
    bool clearDates = false,
  }) {
    return TransactionFilter(
      query: query ?? this.query,
      type: clearType ? null : (type ?? this.type),
      categoryId: clearCategory ? null : (categoryId ?? this.categoryId),
      accountId: clearAccount ? null : (accountId ?? this.accountId),
      from: clearDates ? null : (from ?? this.from),
      to: clearDates ? null : (to ?? this.to),
      limit: limit ?? this.limit,
    );
  }
}
