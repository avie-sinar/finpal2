import 'package:finance_planner/core/database/database_provider.dart';
import 'package:finance_planner/features/commitments/data/commitment_repository.dart';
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

final commitmentDetailProvider =
    StreamProvider.family<CommitmentDetail?, String>(
      (ref, id) => ref.watch(commitmentRepositoryProvider).watchDetail(id),
    );

/// Overdue and soon-due payments for the dashboard.
final dueSoonProvider = StreamProvider<List<DueSoonItem>>(
  (ref) =>
      ref.watch(commitmentRepositoryProvider).watchDueSoon(clock: DateTime.now),
);
