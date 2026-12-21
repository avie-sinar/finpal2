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
    this.categoryIds = const {},
    this.uncategorisedOnly = false,
    this.scopeLabel,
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

  /// Any of these categories (used when a report drills into a category and
  /// its subcategories). Empty means no restriction.
  final Set<String> categoryIds;

  /// Only transactions with no category.
  final bool uncategorisedOnly;

  /// What the list says it is showing when opened from a report, such as a
  /// category name. Display only; it filters nothing by itself.
  final String? scopeLabel;

  bool get isFiltered =>
      query.trim().isNotEmpty ||
      type != null ||
      categoryId != null ||
      accountId != null ||
      categoryIds.isNotEmpty ||
      uncategorisedOnly;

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
    bool clearScope = false,
  }) {
    return TransactionFilter(
      query: query ?? this.query,
      type: clearType ? null : (type ?? this.type),
      categoryId: clearCategory ? null : (categoryId ?? this.categoryId),
      accountId: clearAccount ? null : (accountId ?? this.accountId),
      from: clearDates ? null : (from ?? this.from),
      to: clearDates ? null : (to ?? this.to),
      limit: limit ?? this.limit,
      categoryIds: clearScope ? const {} : categoryIds,
      uncategorisedOnly: clearScope ? false : uncategorisedOnly,
      scopeLabel: clearScope ? null : scopeLabel,
    );
  }
}
