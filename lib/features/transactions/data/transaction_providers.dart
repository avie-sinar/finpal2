import 'package:finance_planner/features/transactions/data/transaction_repository.dart';
import 'package:finance_planner/features/transactions/domain/ledger_transaction.dart';
import 'package:finance_planner/features/transactions/domain/transaction_filter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The list's current search and filters.
class TransactionFilterNotifier extends Notifier<TransactionFilter> {
  @override
  TransactionFilter build() => TransactionFilter.thisMonth(DateTime.now());

  void set(TransactionFilter filter) => state = filter;

  void setQuery(String query) => state = state.copyWith(query: query);

  void loadMore() => state = state.copyWith(
    limit: state.limit + TransactionFilter.defaultLimit,
  );

  void reset() => state = TransactionFilter.thisMonth(DateTime.now());
}

final transactionFilterProvider =
    NotifierProvider<TransactionFilterNotifier, TransactionFilter>(
      TransactionFilterNotifier.new,
    );

final transactionListProvider = StreamProvider<List<LedgerTransaction>>((ref) {
  final filter = ref.watch(transactionFilterProvider);
  return ref.watch(transactionRepositoryProvider).watch(filter);
});

/// The newest transactions regardless of the list's filters.
final recentTransactionsProvider = StreamProvider<List<LedgerTransaction>>(
  (ref) => ref
      .watch(transactionRepositoryProvider)
      .watch(const TransactionFilter(limit: 5)),
);
