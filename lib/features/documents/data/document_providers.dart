import 'dart:io';

import 'package:finance_planner/core/database/database_provider.dart';
import 'package:finance_planner/core/dates/local_date.dart';
import 'package:finance_planner/features/documents/data/document_repository.dart';
import 'package:finance_planner/features/documents/data/file_store.dart';
import 'package:finance_planner/features/documents/domain/document_models.dart';
import 'package:finance_planner/features/reminders/domain/reminder_models.dart'
    show DocumentDeadlineCandidate;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// App-private storage for scans and imported files. Tests override this
/// with a store in a temporary directory.
final fileStoreProvider = FutureProvider<FileStore>((ref) async {
  final base = await getApplicationDocumentsDirectory();
  return FileStore(Directory(p.join(base.path, 'finance_planner_files')));
});

final documentRepositoryProvider = Provider<DocumentRepository>(
  (ref) => DocumentRepository(
    ref.watch(appDatabaseProvider),
    () => ref.read(fileStoreProvider.future),
  ),
);

/// The library's current search and filters.
class DocumentFilterNotifier extends Notifier<DocumentFilter> {
  @override
  DocumentFilter build() => const DocumentFilter();

  void set(DocumentFilter filter) => state = filter;

  void setQuery(String query) => state = state.copyWith(query: query);

  void setKind(DocumentKind? kind) => state = kind == null
      ? state.copyWith(clearKind: true)
      : state.copyWith(kind: kind);

  void toggleFlag(DocumentFlag flag) {
    final next = {...state.flags};
    if (!next.remove(flag)) next.add(flag);
    state = state.copyWith(flags: next);
  }

  void toggleLabel(String labelId) {
    final next = {...state.labelIds};
    if (!next.remove(labelId)) next.add(labelId);
    state = state.copyWith(labelIds: next);
  }

  void toggleExpiry(DocumentExpiry expiry) => state = state.expiry == expiry
      ? state.copyWith(clearExpiry: true)
      : state.copyWith(expiry: expiry);

  /// Clears the built-in and the own label filters.
  void clearFlags() => state = state.copyWith(
    flags: const <DocumentFlag>{},
    labelIds: const <String>{},
    clearExpiry: true,
  );

  void loadMore() =>
      state = state.copyWith(limit: state.limit + DocumentFilter.defaultLimit);
}

final documentFilterProvider =
    NotifierProvider<DocumentFilterNotifier, DocumentFilter>(
      DocumentFilterNotifier.new,
    );

final documentListProvider = StreamProvider<List<LedgerDocument>>((ref) {
  final filter = ref.watch(documentFilterProvider);
  return ref.watch(documentRepositoryProvider).watch(filter);
});

/// Warranty and return dates coming up, so reminders can follow changes.
final documentDeadlinesProvider =
    StreamProvider<List<DocumentDeadlineCandidate>>((ref) {
      final today = dateOnly(DateTime.now());
      return ref
          .watch(documentRepositoryProvider)
          .watchDeadlineCandidates(
            from: today,
            to: DateTime(today.year, today.month, today.day + 150),
          );
    });

/// The user's own labels, with how many documents use each.
final documentLabelsProvider = StreamProvider<List<UserLabel>>(
  (ref) => ref.watch(documentRepositoryProvider).watchLabels(),
);

final documentDetailProvider = StreamProvider.family<DocumentDetail?, String>((
  ref,
  id,
) {
  return ref.watch(documentRepositoryProvider).watchDetail(id);
});

/// Documents attached to one commitment.
final commitmentDocumentsProvider =
    StreamProvider.family<List<LedgerDocument>, String>((ref, commitmentId) {
      return ref
          .watch(documentRepositoryProvider)
          .watchForCommitment(commitmentId);
    });

/// Recent documents offered when attaching one to something. Kept apart from
/// the library's filter so picking never changes what the library shows.
final documentPickerProvider = StreamProvider.autoDispose<List<LedgerDocument>>(
  (ref) => ref
      .watch(documentRepositoryProvider)
      .watch(const DocumentFilter(limit: 200)),
);

/// Files that are missing from the device; recomputed each time the screen
/// opens (and on refresh).
final missingFilesProvider = FutureProvider.autoDispose<List<MissingFile>>(
  (ref) => ref.watch(documentRepositoryProvider).findMissingFiles(),
);
