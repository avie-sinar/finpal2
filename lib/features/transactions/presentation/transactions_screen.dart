import 'package:finance_planner/app/router/app_router.dart';
import 'package:finance_planner/core/dates/local_date.dart';
import 'package:finance_planner/core/widgets/feedback.dart';
import 'package:finance_planner/core/widgets/list_widgets.dart';
import 'package:finance_planner/core/widgets/menu_group.dart';
import 'package:finance_planner/core/widgets/selection.dart';
import 'package:finance_planner/features/categories/data/category_repository.dart';
import 'package:finance_planner/features/categories/domain/category.dart';
import 'package:finance_planner/features/categories/presentation/category_field.dart';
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

  Future<void> _changeCategory() async {
    final ids = _selected.toList();
    final shown = ref.read(transactionListProvider).asData?.value ?? const [];
    final types = {
      for (final tx in shown)
        if (_selected.contains(tx.id)) tx.type,
    };
    if (types.isNotEmpty && types.every((t) => t == TxType.transfer)) {
      showMessage(
        context,
        'Transfers do not have a category.',
        kind: MessageKind.error,
      );
      return;
    }
    final all = await ref.read(categoryRepositoryProvider).getAll();
    if (!mounted) return;
    final onlyIncome =
        types.isNotEmpty &&
        types.every((t) => t == TxType.income || t == TxType.transfer);
    final onlyExpense =
        types.isNotEmpty &&
        types.every((t) => t == TxType.expense || t == TxType.transfer);
    final categories = [
      for (final c in all)
        if (onlyIncome
            ? c.kind == CategoryKind.income
            : onlyExpense
            ? c.kind != CategoryKind.income
            : true)
          c,
    ];
    final choice = await showDialog<_CategoryChoice>(
      context: context,
      builder: (_) =>
          _CategoryChoiceDialog(categories: categories, count: ids.length),
    );
    if (choice == null || !mounted) return;
    final repository = ref.read(transactionRepositoryProvider);
    final result = await repository.changeCategory(ids, choice.categoryId);
    if (!mounted) return;
    result.when(
      ok: (change) {
        _clearSelection();
        final skipped = change.skipped == 0
            ? ''
            : ' ${change.skipped} left as they are (transfers, or a '
                  'category that does not fit).';
        if (change.changed == 0) {
          showMessage(
            context,
            change.skipped == 0
                ? 'Nothing needed changing.'
                : 'Nothing changed.$skipped',
            kind: change.skipped == 0 ? MessageKind.info : MessageKind.error,
          );
          return;
        }
        showMessage(
          context,
          '${change.changed} '
          '${change.changed == 1 ? 'transaction' : 'transactions'} '
          'changed.$skipped',
          actionLabel: 'Undo',
          onAction: () => repository.undoCategoryChange(change.previous),
        );
      },
      err: (failure) =>
          showMessage(context, failure.message, kind: MessageKind.error),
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

  /// Swipe to delete, after asking. The row only leaves when the delete
  /// worked; otherwise (cancelled or refused) it springs back.
  Future<bool> _delete(LedgerTransaction tx) async {
    final confirmed = await confirmAction(
      context,
      title: 'Delete this transaction?',
      message:
          'It will be removed from your accounts and reports. You can undo '
          'this right after.',
      confirmLabel: 'Delete',
    );
    if (!confirmed || !mounted) return false;
    final repository = ref.read(transactionRepositoryProvider);
    final result = await repository.softDelete(tx.id);
    if (!mounted) return false;
    return result.when(
      ok: (_) {
        showMessage(
          context,
          'Transaction deleted',
          actionLabel: 'Undo',
          onAction: () => repository.restore(tx.id),
        );
        return true;
      },
      err: (failure) {
        showMessage(context, failure.message, kind: MessageKind.error);
        return false;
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
                    tooltip: 'Change category',
                    icon: const Icon(Icons.category_outlined),
                    onPressed: _changeCategory,
                  ),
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

  /// Deletes the transaction; true when it was deleted, so the row may go.
  final Future<bool> Function(LedgerTransaction tx) onDelete;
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
                    confirmDismiss: (_) => onDelete(tx),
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

/// The category picked in [_CategoryChoiceDialog]; null id = no category.
class _CategoryChoice {
  const _CategoryChoice(this.categoryId);
  final String? categoryId;
}

class _CategoryChoiceDialog extends StatefulWidget {
  const _CategoryChoiceDialog({required this.categories, required this.count});

  final List<FinanceCategory> categories;
  final int count;

  @override
  State<_CategoryChoiceDialog> createState() => _CategoryChoiceDialogState();
}

class _CategoryChoiceDialogState extends State<_CategoryChoiceDialog> {
  String? _categoryId;
  bool _picked = false;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(
        widget.count == 1
            ? 'Change category'
            : 'Change category of ${widget.count} transactions',
      ),
      content: SizedBox(
        width: double.maxFinite,
        child: CategoryField(
          categories: widget.categories,
          value: _categoryId,
          emptyLabel: 'No category',
          placeholder: 'Choose a category',
          onChanged: (value) => setState(() {
            _categoryId = value;
            _picked = true;
          }),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _picked
              ? () => Navigator.of(context).pop(_CategoryChoice(_categoryId))
              : null,
          child: const Text('Apply'),
        ),
      ],
    );
  }
}
