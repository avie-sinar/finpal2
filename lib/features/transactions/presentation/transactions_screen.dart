import 'package:finance_planner/app/router/app_router.dart';
import 'package:finance_planner/core/dates/local_date.dart';
import 'package:finance_planner/core/widgets/feedback.dart';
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
        showMessage(context, failure.message);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final filter = ref.watch(transactionFilterProvider);
    final transactions = ref.watch(transactionListProvider);
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: _searching
            ? TextField(
                controller: _search,
                autofocus: true,
                decoration: const InputDecoration(
                  hintText: 'Search title, notes, category, items',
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
                Icon(
                  Icons.calendar_month_outlined,
                  size: 18,
                  color: scheme.outline,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    describePeriod(filter),
                    style: Theme.of(context).textTheme.labelLarge,
                  ),
                ),
              ],
            ),
          ),
          if (filter.scopeLabel != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 8, 4),
              child: Row(
                children: [
                  Icon(
                    Icons.filter_alt_outlined,
                    size: 18,
                    color: scheme.outline,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Showing ${filter.scopeLabel}',
                      style: Theme.of(context).textTheme.labelLarge,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  TextButton(
                    onPressed: () => ref
                        .read(transactionFilterProvider.notifier)
                        .set(filter.copyWith(clearScope: true)),
                    child: const Text('Clear'),
                  ),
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
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.filtered});

  final bool filtered;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.receipt_long_outlined, size: 48, color: scheme.outline),
            const SizedBox(height: 16),
            Text(
              filtered
                  ? 'Nothing matches your search or filters.'
                  : 'No transactions in this period.',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 16),
            if (!filtered)
              FilledButton.icon(
                onPressed: () => context.push(AppRoutes.addTransaction),
                icon: const Icon(Icons.add),
                label: const Text('Add a transaction'),
              ),
          ],
        ),
      ),
    );
  }
}

class _TransactionList extends ConsumerWidget {
  const _TransactionList({
    required this.items,
    required this.limit,
    required this.onDelete,
  });

  final List<LedgerTransaction> items;
  final int limit;
  final Future<void> Function(LedgerTransaction tx) onDelete;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final today = DateTime.now();
    final scheme = Theme.of(context).colorScheme;
    final children = <Widget>[];
    DateTime? currentDay;
    for (final tx in items) {
      if (currentDay != tx.occurredOn) {
        currentDay = tx.occurredOn;
        children.add(
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
            child: Text(
              formatDayHeading(tx.occurredOn, today: today),
              style: Theme.of(
                context,
              ).textTheme.titleSmall?.copyWith(color: scheme.outline),
            ),
          ),
        );
      }
      children.add(
        Dismissible(
          key: ValueKey(tx.id),
          direction: DismissDirection.endToStart,
          background: Container(
            color: scheme.errorContainer,
            alignment: Alignment.centerRight,
            padding: const EdgeInsets.only(right: 24),
            child: Icon(Icons.delete_outline, color: scheme.onErrorContainer),
          ),
          onDismissed: (_) => onDelete(tx),
          child: TransactionTile(
            transaction: tx,
            onTap: () => context.push(AppRoutes.editTransaction(tx.id)),
          ),
        ),
      );
    }
    if (items.length >= limit) {
      children.add(
        Padding(
          padding: const EdgeInsets.all(16),
          child: OutlinedButton(
            onPressed: ref.read(transactionFilterProvider.notifier).loadMore,
            child: const Text('Show older transactions'),
          ),
        ),
      );
    }
    return ListView(
      padding: const EdgeInsets.only(bottom: 96),
      children: children,
    );
  }
}
