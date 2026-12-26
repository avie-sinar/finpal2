import 'package:finance_planner/app/router/app_router.dart';
import 'package:finance_planner/core/dates/local_date.dart';
import 'package:finance_planner/core/money/money.dart';
import 'package:finance_planner/core/widgets/list_widgets.dart';
import 'package:finance_planner/core/widgets/menu_group.dart';
import 'package:finance_planner/core/widgets/money_text.dart';
import 'package:finance_planner/features/documents/data/document_providers.dart';
import 'package:finance_planner/features/documents/domain/document_models.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

IconData documentKindIcon(DocumentKind kind) => switch (kind) {
  DocumentKind.receipt => Icons.receipt_long_outlined,
  DocumentKind.invoice => Icons.description_outlined,
  DocumentKind.bill => Icons.request_quote_outlined,
  DocumentKind.other => Icons.insert_drive_file_outlined,
};

/// The document library: search, filter by kind, open a document.
class DocumentsScreen extends ConsumerStatefulWidget {
  const DocumentsScreen({super.key});

  @override
  ConsumerState<DocumentsScreen> createState() => _DocumentsScreenState();
}

class _DocumentsScreenState extends ConsumerState<DocumentsScreen> {
  final TextEditingController _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final filter = ref.watch(documentFilterProvider);
    final notifier = ref.read(documentFilterProvider.notifier);
    final documents = ref.watch(documentListProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Documents')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => context.push(AppRoutes.scanReceipt),
        icon: const Icon(Icons.document_scanner_outlined),
        label: const Text('Add receipt'),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: TextField(
              controller: _search,
              decoration: InputDecoration(
                filled: true,
                fillColor: Theme.of(context).colorScheme.surfaceContainerHigh,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(28),
                  borderSide: BorderSide.none,
                ),
                prefixIcon: const Icon(Icons.search),
                hintText: 'Search merchant, notes or amount (e.g. <20)',
                suffixIcon: filter.query.isEmpty
                    ? null
                    : IconButton(
                        icon: const Icon(Icons.clear),
                        tooltip: 'Clear search',
                        onPressed: () {
                          _search.clear();
                          notifier.setQuery('');
                        },
                      ),
              ),
              textInputAction: TextInputAction.search,
              onChanged: notifier.setQuery,
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              children: [
                ChoiceChip(
                  label: const Text('All'),
                  selected: filter.kind == null,
                  onSelected: (_) => notifier.setKind(null),
                ),
                for (final kind in DocumentKind.values) ...[
                  const SizedBox(width: 8),
                  ChoiceChip(
                    label: Text(kind.label),
                    selected: filter.kind == kind,
                    onSelected: (_) => notifier.setKind(kind),
                  ),
                ],
              ],
            ),
          ),
          Expanded(
            child: documents.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (error, stack) =>
                  const Center(child: Text('Documents could not be loaded.')),
              data: (items) {
                if (items.isEmpty) {
                  final filtered =
                      filter.query.isNotEmpty || filter.kind != null;
                  return EmptyState(
                    icon: Icons.receipt_long_outlined,
                    title: filtered
                        ? 'No documents match.'
                        : 'No documents yet',
                    message: filtered
                        ? null
                        : 'Tap "Add receipt" to scan or import one.',
                  );
                }
                return ListView(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
                  children: [
                    MenuGroup(
                      dividerIndent: RowTile.dividerIndent,
                      children: [for (final doc in items) _DocumentTile(doc)],
                    ),
                    if (items.length >= filter.limit)
                      TextButton(
                        onPressed: notifier.loadMore,
                        child: const Text('Load more'),
                      ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _DocumentTile extends StatelessWidget {
  const _DocumentTile(this.doc);

  final LedgerDocument doc;

  @override
  Widget build(BuildContext context) {
    final date = doc.documentDate == null
        ? 'No date'
        : formatShortDate(parseIsoDate(doc.documentDate!));
    final pages = '${doc.pageCount} ${doc.pageCount == 1 ? 'page' : 'pages'}';
    final scheme = Theme.of(context).colorScheme;
    return RowTile(
      leading: IconTile(
        icon: documentKindIcon(doc.kind),
        color: scheme.primary,
        size: 40,
      ),
      title: doc.merchant ?? 'Unnamed ${doc.kind.label.toLowerCase()}',
      subtitle: '$date · ${doc.kind.label} · $pages',
      trailing: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          if (doc.totalMinor != null)
            MoneyText(
              Money(doc.totalMinor!, currencyCode: doc.currencyCode),
              style: Theme.of(
                context,
              ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
            ),
          if (doc.linkedTransactionCount > 0)
            Icon(Icons.link, size: 16, color: scheme.onSurfaceVariant),
        ],
      ),
      onTap: () => context.push(AppRoutes.document(doc.id)),
    );
  }
}
