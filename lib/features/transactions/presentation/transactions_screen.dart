import 'package:finance_planner/app/router/app_router.dart';
import 'package:finance_planner/core/dates/local_date.dart';
import 'package:finance_planner/core/widgets/feedback.dart';
import 'package:finance_planner/core/widgets/list_widgets.dart';
import 'package:finance_planner/core/widgets/menu_group.dart';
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
        showMessage(context, failure.message, kind: MessageKind.error);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final filter = ref.watch(transactionFilterProvider);
    final transactions = ref.watch(transactionListProvider);

    return Scaffold(
      appBar: AppBar(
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
                    ),
            ),
          ),
        ],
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
  });

  final List<LedgerTransaction> items;
  final int limit;
  final Future<void> Function(LedgerTransaction tx) onDelete;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final today = DateTime.now();
    final scheme = Theme.of(context).colorScheme;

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
                Dismissible(
                  key: ValueKey(tx.id),
                  direction: DismissDirection.endToStart,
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
                    onTap: () => context.push(AppRoutes.editTransaction(tx.id)),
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
