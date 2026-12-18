import 'dart:io';

import 'package:finance_planner/core/database/database_provider.dart';
import 'package:finance_planner/features/documents/data/document_repository.dart';
import 'package:finance_planner/features/documents/data/file_store.dart';
import 'package:finance_planner/features/documents/domain/document_models.dart';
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

final documentDetailProvider =
    StreamProvider.family<DocumentDetail?, String>((ref, id) {
  return ref.watch(documentRepositoryProvider).watchDetail(id);
});
