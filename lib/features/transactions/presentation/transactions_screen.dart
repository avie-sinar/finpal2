import 'package:finance_planner/app/router/app_router.dart';
import 'package:finance_planner/core/dates/local_date.dart';
import 'package:finance_planner/core/widgets/feedback.dart';
import 'package:finance_planner/core/widgets/list_widgets.dart';
import 'package:finance_planner/core/widgets/menu_group.dart';
import 'package:finance_planner/core/widgets/selection.dart';
import 'package:finance_planner/features/documents/data/document_exporter.dart';
import 'package:finance_planner/features/reports/data/report_exporter.dart';
import 'package:finance_planner/features/transactions/data/transaction_providers.dart';
import 'package:finance_planner/features/transactions/data/transaction_repository.dart';
import 'package:finance_planner/features/transactions/domain/ledger_transaction.dart';
import 'package:finance_planner/features/transactions/presentation/transaction_filter_sheet.dart';
import 'package:finance_planner/features/transactions/presentation/transaction_tile.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

class TransactionsScreen extends ConsumerStatefulWidget {
  const TransactionsScreen({super.key});

  @override
  ConsumerState<TransactionsScreen> createState() => _TransactionsScreenState();
}

class _TransactionsScreenState extends ConsumerState<TransactionsScreen> {
  final TextEditingController _search = TextEditingController();
  bool _searching = false;
  final Set<String> _selected = {};

  bool get _selecting => _selected.isNotEmpty;

  List<LedgerTransaction> get _items =>
      ref.read(transactionListProvider).asData?.value ??
      const <LedgerTransaction>[];

  void _toggle(String id) => setState(() {
    if (!_selected.remove(id)) _selected.add(id);
  });

  void _start(String id) => setState(() => _selected.add(id));

  void _clearSelection() => setState(_selected.clear);

  void _toggleAll() {
    final ids = [for (final tx in _items) tx.id];
    setState(() {
      if (ids.every(_selected.contains)) {
        _selected.clear();
      } else {
        _selected.addAll(ids);
      }
    });
  }

  Future<void> _deleteSelected() async {
    final ids = _selected.toList();
    final confirmed = await confirmAction(
      context,
      title: ids.length == 1
          ? 'Delete 1 transaction?'
          : 'Delete ${ids.length} transactions?',
      message:
          'They will be removed from your accounts and reports. You can '
          'undo this right after.',
      confirmLabel: 'Delete',
    );
    if (!confirmed || !mounted) return;
    final repository = ref.read(transactionRepositoryProvider);
    final deleted = <String>[];
    String? problem;
    for (final id in ids) {
      final result = await repository.softDelete(id);
      result.when(
        ok: (_) => deleted.add(id),
        err: (f) => problem ??= f.message,
      );
    }
    if (!mounted) return;
    _clearSelection();
    if (deleted.isEmpty) {
      showMessage(
        context,
        problem ?? 'Nothing was deleted.',
        kind: MessageKind.error,
      );
      return;
    }
    final failed = ids.length - deleted.length;
    showMessage(
      context,
      failed == 0
          ? (deleted.length == 1
                ? 'Transaction deleted'
                : '${deleted.length} transactions deleted')
          : '${deleted.length} deleted. $failed could not be deleted: '
                '$problem',
      kind: failed == 0 ? MessageKind.info : MessageKind.error,
      actionLabel: 'Undo',
      onAction: () =>
          Future.wait([for (final id in deleted) repository.restore(id)]),
    );
  }

  Future<void> _exportSelected() async {
    final ids = _selected.toList();
    final say = MessageSender.of(context);
    final exporter = ref.read(reportExporterProvider);
    final sharer = ref.read(fileSharerProvider);
    ExportedFile? made;
    try {
      made = await exporter.exportTransactionsCsvFor(ids);
      await sharer.shareFiles([
        made.file,
      ], subject: 'Finance Planner transactions');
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

  void _stopSearching() {
    _search.clear();
    ref.read(transactionFilterProvider.notifier).setQuery('');
    setState(() => _searching = false);
  }

  Future<void> _delete(LedgerTransaction tx) async {
    final repository = ref.read(transactionRepositoryProvider);
    final result = await repository.softDelete(tx.id);
    if (!mounted) return;
    result.when(
      ok: (_) => showMessage(
        context,
        'Transaction deleted',
        actionLabel: 'Undo',
        onAction: () => repository.restore(tx.id),
      ),
      err: (failure) {
        // The row was swiped away but not deleted; reload the list.
        ref.invalidate(transactionListProvider);
        showMessage(context, failure.message, kind: MessageKind.error);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final filter = ref.watch(transactionFilterProvider);
    final transactions = ref.watch(transactionListProvider);

    final ids = [
      for (final tx in transactions.asData?.value ?? const []) tx.id,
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
                allSelected: ids.isNotEmpty && ids.every(_selected.contains),
                onClose: _clearSelection,
                onToggleAll: _toggleAll,
                actions: [
                  IconButton(
                    tooltip: 'Export to CSV',
                    icon: const Icon(Icons.ios_share),
                    onPressed: _exportSelected,
                  ),
                  IconButton(
                    tooltip: 'Delete',
                    icon: const Icon(Icons.delete_outline),
                    onPressed: _deleteSelected,
                  ),
                ],
              )
            : AppBar(
                title: _searching
                    ? TextField(
                        controller: _search,
                        autofocus: true,
                        decoration: const InputDecoration(
                          hintText: 'Search text or amount (e.g. >=50)',
                          filled: false,
                          border: InputBorder.none,
                        ),
                        onChanged: ref
                            .read(transactionFilterProvider.notifier)
                            .setQuery,
                      )
                    : const Text('Transactions'),
                actions: [
                  if (_searching)
                    IconButton(
                      tooltip: 'Close search',
                      icon: const Icon(Icons.close),
                      onPressed: _stopSearching,
                    )
                  else
                    IconButton(
                      tooltip: 'Search',
                      icon: const Icon(Icons.search),
                      onPressed: () => setState(() => _searching = true),
                    ),
                  IconButton(
                    tooltip: 'Filter',
                    icon: Badge(
                      isLabelVisible: filter.isFiltered,
                      child: const Icon(Icons.filter_list),
                    ),
                    onPressed: () => showModalBottomSheet<void>(
                      useRootNavigator: true,
                      context: context,
                      isScrollControlled: true,
                      showDragHandle: true,
                      builder: (_) => const TransactionFilterSheet(),
                    ),
                  ),
                ],
              ),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
              child: Row(
                children: [
                  _InfoChip(
                    icon: Icons.calendar_month_outlined,
                    label: describePeriod(filter),
                  ),
                  if (filter.scopeLabel != null) ...[
                    const SizedBox(width: 8),
                    Flexible(
                      child: _InfoChip(
                        icon: Icons.filter_alt_outlined,
                        label: 'Showing ${filter.scopeLabel}',
                        onClear: () => ref
                            .read(transactionFilterProvider.notifier)
                            .set(filter.copyWith(clearScope: true)),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            Expanded(
              child: transactions.when(
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (error, stack) => const Center(
                  child: Text('Transactions could not be loaded.'),
                ),
                data: (items) => items.isEmpty
                    ? _EmptyState(filtered: filter.isFiltered)
                    : _TransactionList(
                        items: items,
                        limit: filter.limit,
                        onDelete: _delete,
                        selected: _selected,
                        onToggle: _toggle,
                        onStart: _start,
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _InfoChip extends StatelessWidget {
  const _InfoChip({required this.icon, required this.label, this.onClear});

  final IconData icon;
  final String label;
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.primary.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(12, 6, onClear == null ? 12 : 4, 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 16, color: scheme.primary),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                label,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(
                  context,
                ).textTheme.labelLarge?.copyWith(color: scheme.primary),
              ),
            ),
            if (onClear != null)
              InkWell(
                onTap: onClear,
                borderRadius: BorderRadius.circular(12),
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                  child: Text('Clear'),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.filtered});

  final bool filtered;

  @override
  Widget build(BuildContext context) {
    return EmptyState(
      icon: Icons.receipt_long_outlined,
      title: filtered
          ? 'Nothing matches your search or filters.'
          : 'No transactions in this period.',
      action: filtered
          ? null
          : FilledButton.icon(
              onPressed: () => context.push(AppRoutes.addTransaction),
              icon: const Icon(Icons.add),
              label: const Text('Add a transaction'),
            ),
    );
  }
}

class _TransactionList extends ConsumerWidget {
  const _TransactionList({
    required this.items,
    required this.limit,
    required this.onDelete,
    required this.selected,
    required this.onToggle,
    required this.onStart,
  });

  final List<LedgerTransaction> items;
  final int limit;
  final Future<void> Function(LedgerTransaction tx) onDelete;
  final Set<String> selected;
  final void Function(String id) onToggle;
  final void Function(String id) onStart;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final today = DateTime.now();
    final scheme = Theme.of(context).colorScheme;
    final selecting = selected.isNotEmpty;

    // Group the (already date-ordered) rows into one card per day.
    final days = <DateTime, List<LedgerTransaction>>{};
    for (final tx in items) {
      days.putIfAbsent(tx.occurredOn, () => []).add(tx);
    }

    final children = <Widget>[];
    for (final entry in days.entries) {
      children
        ..add(
          SectionHeader(
            title: formatDayHeading(entry.key, today: today),
            padding: const EdgeInsets.fromLTRB(4, 16, 4, 8),
          ),
        )
        ..add(
          MenuGroup(
            dividerIndent: RowTile.dividerIndent,
            children: [
              for (final tx in entry.value)
                SelectionRow(
                  key: ValueKey('select-${tx.id}'),
                  selected: selected.contains(tx.id),
                  selecting: selecting,
                  onLongPress: () =>
                      selecting ? onToggle(tx.id) : onStart(tx.id),
                  child: Dismissible(
                    key: ValueKey(tx.id),
                    direction: selecting
                        ? DismissDirection.none
                        : DismissDirection.endToStart,
                    background: Container(
                      color: scheme.errorContainer,
                      alignment: Alignment.centerRight,
                      padding: const EdgeInsets.only(right: 24),
                      child: Icon(
                        Icons.delete_outline,
                        color: scheme.onErrorContainer,
                      ),
                    ),
                    onDismissed: (_) => onDelete(tx),
                    child: TransactionTile(
                      transaction: tx,
                      onTap: () => selecting
                          ? onToggle(tx.id)
                          : context.push(AppRoutes.editTransaction(tx.id)),
                    ),
                  ),
                ),
            ],
          ),
        );
    }
    if (items.length >= limit) {
      children.add(
        Padding(
          padding: const EdgeInsets.only(top: 16),
          child: OutlinedButton(
            onPressed: ref.read(transactionFilterProvider.notifier).loadMore,
            child: const Text('Show older transactions'),
          ),
        ),
      );
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 96),
      children: children,
    );
  }
}
