import 'dart:async';
import 'dart:io';

import 'package:finance_planner/app/router/app_router.dart';
import 'package:finance_planner/core/dates/local_date.dart';
import 'package:finance_planner/core/money/money.dart';
import 'package:finance_planner/core/widgets/feedback.dart';
import 'package:finance_planner/core/widgets/list_widgets.dart';
import 'package:finance_planner/core/widgets/menu_group.dart';
import 'package:finance_planner/core/widgets/money_text.dart';
import 'package:finance_planner/core/widgets/selection.dart';
import 'package:finance_planner/features/documents/data/document_exporter.dart';
import 'package:finance_planner/features/documents/data/document_providers.dart';
import 'package:finance_planner/features/documents/domain/document_models.dart';
import 'package:finance_planner/features/documents/presentation/document_flag_widgets.dart';
import 'package:finance_planner/features/documents/presentation/document_labels_editor.dart';
import 'package:finance_planner/features/reports/data/report_exporter.dart';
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
  final Set<String> _selected = {};
  bool _busy = false;

  bool get _selecting => _selected.isNotEmpty;

  List<LedgerDocument> get _shown =>
      ref.read(documentListProvider).asData?.value ?? const <LedgerDocument>[];

  void _toggle(String id) => setState(() {
    if (!_selected.remove(id)) _selected.add(id);
  });

  void _start(String id) => setState(() => _selected.add(id));

  void _clearSelection() => setState(_selected.clear);

  void _toggleAll() {
    final ids = [for (final d in _shown) d.id];
    setState(() {
      if (ids.every(_selected.contains)) {
        _selected.clear();
      } else {
        _selected.addAll(ids);
      }
    });
  }

  Future<void> _changeLabels() async {
    final ids = _selected.toList();
    final change = await showBulkLabelsSheet(context, count: ids.length);
    if (change == null || !mounted) return;
    final result = await ref
        .read(documentRepositoryProvider)
        .changeLabels(
          ids,
          addFlags: change.add ? change.flags : const {},
          removeFlags: change.add ? const {} : change.flags,
          addLabelIds: change.add ? change.labelIds : const {},
          removeLabelIds: change.add ? const {} : change.labelIds,
        );
    if (!mounted) return;
    result.when(
      ok: (changed) {
        _clearSelection();
        showMessage(
          context,
          changed == 0
              ? 'Nothing needed changing'
              : (changed == 1
                    ? 'Labels changed on 1 document'
                    : 'Labels changed on $changed documents'),
        );
      },
      err: (failure) =>
          showMessage(context, failure.message, kind: MessageKind.error),
    );
  }

  Future<void> _deleteSelected() async {
    final ids = _selected.toList();
    final confirmed = await confirmAction(
      context,
      title: ids.length == 1
          ? 'Delete 1 document?'
          : 'Delete ${ids.length} documents?',
      message:
          'The transactions they are attached to are kept. You can undo '
          'this right after.',
      confirmLabel: 'Delete',
    );
    if (!confirmed || !mounted) return;
    final repository = ref.read(documentRepositoryProvider);
    final done = <String>[];
    String? problem;
    for (final id in ids) {
      final result = await repository.delete(id);
      result.when(ok: (_) => done.add(id), err: (f) => problem ??= f.message);
    }
    if (!mounted) return;
    _clearSelection();
    if (done.isEmpty) {
      showMessage(
        context,
        problem ?? 'Nothing was deleted.',
        kind: MessageKind.error,
      );
      return;
    }
    final failed = ids.length - done.length;
    showMessage(
      context,
      failed == 0
          ? (done.length == 1
                ? 'Document deleted'
                : '${done.length} documents deleted')
          : '${done.length} deleted. $failed could not be deleted: $problem',
      kind: failed == 0 ? MessageKind.info : MessageKind.error,
      actionLabel: 'Undo',
      onAction: () =>
          Future.wait([for (final id in done) repository.restore(id)]),
    );
  }

  /// Shares one PDF per document, or all the page images, in one go. Copies
  /// are made in a temporary folder; the app's own files are never handed out.
  Future<void> _exportFiles({required bool asPdf}) async {
    if (_busy) return;
    final ids = _selected.toList();
    setState(() => _busy = true);
    final say = MessageSender.of(context);
    final repository = ref.read(documentRepositoryProvider);
    final sharer = ref.read(fileSharerProvider);
    DocumentExporter? exporter;
    final files = <File>[];
    var skipped = 0;
    try {
      final maker = await ref.read(documentExporterProvider.future);
      exporter = maker;
      say.show('Preparing the files…');
      for (final id in ids) {
        final detail = await repository.get(id);
        if (detail == null) {
          skipped++;
          continue;
        }
        try {
          if (asPdf) {
            files.add(await maker.exportPdf(detail));
          } else {
            files.addAll(await maker.exportImages(detail));
          }
        } on FormatException {
          skipped++;
        }
      }
      if (files.isEmpty) {
        say.show(
          asPdf
              ? 'These pages cannot be put in a PDF. Share the images '
                    'instead.'
              : 'There was nothing to export.',
          kind: MessageKind.error,
        );
      } else {
        await sharer.shareFiles(files);
        if (skipped > 0) {
          say.show(
            skipped == 1
                ? '1 document could not be included.'
                : '$skipped documents could not be included.',
            kind: MessageKind.error,
          );
        }
      }
    } on Object {
      say.show('The files could not be created.', kind: MessageKind.error);
    } finally {
      if (exporter != null && files.isNotEmpty) await exporter.cleanUp(files);
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _exportCsv() async {
    final say = MessageSender.of(context);
    final exporter = ref.read(reportExporterProvider);
    final sharer = ref.read(fileSharerProvider);
    ExportedFile? made;
    try {
      made = await exporter.exportDocumentsCsv([
        for (final d in _shown)
          if (_selected.contains(d.id)) d,
      ]);
      await sharer.shareFiles([
        made.file,
      ], subject: 'Finance Planner documents');
    } on Object {
      say.show('The file could not be created.', kind: MessageKind.error);
    } finally {
      if (made != null) await exporter.cleanUp([made.file]);
    }
  }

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
    final ownLabels =
        ref.watch(documentLabelsProvider).asData?.value ?? const <UserLabel>[];

    final shownIds = [
      for (final d in documents.asData?.value ?? const <LedgerDocument>[]) d.id,
    ];
    return PopScope(
      canPop: !_selecting,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _clearSelection();
      },
      child: Scaffold(
        appBar: _selecting
            ? selectionAppBar(
                count: _selected.length,
                allSelected:
                    shownIds.isNotEmpty && shownIds.every(_selected.contains),
                onClose: _clearSelection,
                onToggleAll: _toggleAll,
                actions: [
                  IconButton(
                    tooltip: 'Labels',
                    icon: const Icon(Icons.label_outline),
                    onPressed: _changeLabels,
                  ),
                  IconButton(
                    tooltip: 'Delete',
                    icon: const Icon(Icons.delete_outline),
                    onPressed: _deleteSelected,
                  ),
                  PopupMenuButton<String>(
                    tooltip: 'Export',
                    icon: const Icon(Icons.ios_share),
                    onSelected: (value) {
                      switch (value) {
                        case 'pdf':
                          unawaited(_exportFiles(asPdf: true));
                        case 'images':
                          unawaited(_exportFiles(asPdf: false));
                        case 'csv':
                          unawaited(_exportCsv());
                      }
                    },
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'pdf', child: Text('Export to PDF')),
                      PopupMenuItem(
                        value: 'images',
                        child: Text('Export as images'),
                      ),
                      PopupMenuItem(value: 'csv', child: Text('Export to CSV')),
                    ],
                  ),
                ],
              )
            : AppBar(
                title: const Text('Documents'),
                actions: [
                  IconButton(
                    tooltip: 'Your labels',
                    icon: const Icon(Icons.label_outline),
                    onPressed: () => showManageLabelsSheet(context),
                  ),
                ],
              ),
        floatingActionButton: _selecting
            ? null
            : FloatingActionButton.extended(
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
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Row(
                children: [
                  for (final expiry in DocumentExpiry.values) ...[
                    FilterChip(
                      avatar: Icon(
                        expiry == DocumentExpiry.soon
                            ? Icons.schedule
                            : Icons.event_busy_outlined,
                        size: 18,
                        color: expiry == DocumentExpiry.soon
                            ? const Color(0xFFF59E0B)
                            : Theme.of(context).colorScheme.error,
                      ),
                      label: Text(expiry.label),
                      selected: filter.expiry == expiry,
                      onSelected: (_) => notifier.toggleExpiry(expiry),
                    ),
                    const SizedBox(width: 8),
                  ],
                  for (final flag in DocumentFlag.values) ...[
                    FilterChip(
                      avatar: Icon(
                        documentFlagIcon(flag),
                        size: 18,
                        color: documentFlagColor(flag),
                      ),
                      label: Text(flag.label),
                      selected: filter.flags.contains(flag),
                      onSelected: (_) => notifier.toggleFlag(flag),
                    ),
                    const SizedBox(width: 8),
                  ],
                  for (final label in ownLabels) ...[
                    FilterChip(
                      avatar: const Icon(
                        Icons.label_outline,
                        size: 18,
                        color: Color(0xFF0EA5E9),
                      ),
                      label: Text(label.name),
                      selected: filter.labelIds.contains(label.id),
                      onSelected: (_) => notifier.toggleLabel(label.id),
                    ),
                    const SizedBox(width: 8),
                  ],
                  if (filter.flags.isNotEmpty ||
                      filter.labelIds.isNotEmpty ||
                      filter.expiry != null)
                    TextButton(
                      onPressed: notifier.clearFlags,
                      child: const Text('Clear'),
                    ),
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
                    final filtered = filter.isFiltered;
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
                        children: [
                          for (final doc in items)
                            SelectionRow(
                              key: ValueKey('select-${doc.id}'),
                              selected: _selected.contains(doc.id),
                              selecting: _selecting,
                              onLongPress: () =>
                                  _selecting ? _toggle(doc.id) : _start(doc.id),
                              child: _DocumentTile(
                                doc,
                                onTap: _selecting
                                    ? () => _toggle(doc.id)
                                    : null,
                              ),
                            ),
                        ],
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
      ),
    );
  }
}

class _DocumentTile extends StatelessWidget {
  const _DocumentTile(this.doc, {this.onTap});

  final LedgerDocument doc;

  /// Replaces opening the document (while rows are being selected).
  final VoidCallback? onTap;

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
      footer: doc.labels.isEmpty && doc.deadlines.isEmpty
          ? null
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final deadline in doc.deadlines)
                  Text(
                    deadlineText(deadline, DateTime.now()),
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: deadlineColor(
                        context,
                        deadline.statusOn(DateTime.now()),
                      ),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                if (doc.labels.isNotEmpty)
                  Wrap(
                    spacing: 4,
                    runSpacing: 2,
                    children: [
                      for (final label in doc.labels)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(
                              0xFF0EA5E9,
                            ).withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            label.name,
                            style: Theme.of(context).textTheme.labelSmall,
                          ),
                        ),
                    ],
                  ),
              ],
            ),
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
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              DocumentFlagIcons(doc.flags),
              if (doc.linkedTransactionCount > 0)
                Padding(
                  padding: const EdgeInsets.only(left: 4),
                  child: Icon(
                    Icons.link,
                    size: 16,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
            ],
          ),
        ],
      ),
      onTap: onTap ?? () => context.push(AppRoutes.document(doc.id)),
    );
  }
}
