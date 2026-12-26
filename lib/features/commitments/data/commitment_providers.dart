import 'package:finance_planner/core/database/database_provider.dart';
import 'package:finance_planner/core/dates/local_date.dart';
import 'package:finance_planner/features/commitments/data/commitment_repository.dart';
import 'package:finance_planner/features/commitments/domain/commitment_filter.dart';
import 'package:finance_planner/features/commitments/domain/commitment_models.dart';
import 'package:finance_planner/features/foundation/data/profile_repository.dart';
import 'package:finance_planner/features/transactions/data/transaction_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final commitmentRepositoryProvider = Provider<CommitmentRepository>(
  (ref) => CommitmentRepository(
    ref.watch(appDatabaseProvider),
    ref.watch(profileRepositoryProvider),
    ref.watch(transactionRepositoryProvider),
  ),
);

final commitmentListProvider = StreamProvider<List<LedgerCommitment>>(
  (ref) => ref.watch(commitmentRepositoryProvider).watchList(),
);

/// The commitments list's current search and filters.
class CommitmentFilterNotifier extends Notifier<CommitmentFilter> {
  @override
  CommitmentFilter build() => const CommitmentFilter();

  void set(CommitmentFilter filter) => state = filter;

  void setQuery(String query) => state = state.copyWith(query: query);
}

final commitmentFilterProvider =
    NotifierProvider<CommitmentFilterNotifier, CommitmentFilter>(
      CommitmentFilterNotifier.new,
    );

/// [commitmentListProvider] with the search and filters applied.
final filteredCommitmentsProvider =
    Provider<AsyncValue<List<LedgerCommitment>>>((ref) {
      final filter = ref.watch(commitmentFilterProvider);
      return ref
          .watch(commitmentListProvider)
          .whenData((items) => filter.apply(items, dateOnly(DateTime.now())));
    });

final commitmentDetailProvider =
    StreamProvider.family<CommitmentDetail?, String>(
      (ref, id) => ref.watch(commitmentRepositoryProvider).watchDetail(id),
    );

/// Overdue and soon-due payments for the dashboard.
final dueSoonProvider = StreamProvider<List<DueSoonItem>>(
  (ref) =>
      ref.watch(commitmentRepositoryProvider).watchDueSoon(clock: DateTime.now),
);
