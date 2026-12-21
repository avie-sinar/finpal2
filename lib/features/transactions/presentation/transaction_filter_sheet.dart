import 'package:finance_planner/core/dates/local_date.dart';
import 'package:finance_planner/features/accounts/data/account_repository.dart';
import 'package:finance_planner/features/categories/data/category_repository.dart';
import 'package:finance_planner/features/categories/domain/category.dart';
import 'package:finance_planner/features/transactions/data/transaction_providers.dart';
import 'package:finance_planner/features/transactions/domain/ledger_transaction.dart';
import 'package:finance_planner/features/transactions/domain/transaction_filter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Text describing a filter's date range, such as `Dec 2026` or `All time`.
String describePeriod(TransactionFilter filter) {
  final from = filter.from;
  final to = filter.to;
  if (from == null && to == null) return 'All time';
  if (from != null && to != null && from.day == 1 && lastOfMonth(from) == to) {
    return formatMonthYear(from);
  }
  final start = from == null ? 'Start' : formatShortDate(from);
  final end = to == null ? 'now' : formatShortDate(to);
  return '$start – $end';
}

class TransactionFilterSheet extends ConsumerStatefulWidget {
  const TransactionFilterSheet({super.key});

  @override
  ConsumerState<TransactionFilterSheet> createState() =>
      _TransactionFilterSheetState();
}

class _TransactionFilterSheetState
    extends ConsumerState<TransactionFilterSheet> {
  late TransactionFilter _draft;

  @override
  void initState() {
    super.initState();
    _draft = ref.read(transactionFilterProvider);
  }

  void _setRange(DateTime? from, DateTime? to) {
    setState(() {
      _draft = from == null && to == null
          ? _draft.copyWith(clearDates: true)
          : TransactionFilter(
              query: _draft.query,
              type: _draft.type,
              categoryId: _draft.categoryId,
              accountId: _draft.accountId,
              from: from,
              to: to,
              limit: _draft.limit,
              categoryIds: _draft.categoryIds,
              uncategorisedOnly: _draft.uncategorisedOnly,
              scopeLabel: _draft.scopeLabel,
            );
    });
  }

  Future<void> _pickCustomRange() async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: DateTime(now.year + 1, 12, 31),
      initialDateRange: _draft.from != null && _draft.to != null
          ? DateTimeRange(start: _draft.from!, end: _draft.to!)
          : null,
    );
    if (picked != null) {
      _setRange(dateOnly(picked.start), dateOnly(picked.end));
    }
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final categories =
        ref.watch(categoriesProvider).value ?? const <FinanceCategory>[];
    final accounts = ref.watch(accountsWithBalancesProvider).value ?? const [];
    final lastMonth = DateTime(now.year, now.month - 1);

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Filter', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 16),
          Text('Type', style: Theme.of(context).textTheme.labelLarge),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [
              ChoiceChip(
                label: const Text('All'),
                selected: _draft.type == null,
                onSelected: (_) =>
                    setState(() => _draft = _draft.copyWith(clearType: true)),
              ),
              for (final type in TxType.values)
                ChoiceChip(
                  label: Text(type.label),
                  selected: _draft.type == type,
                  onSelected: (_) =>
                      setState(() => _draft = _draft.copyWith(type: type)),
                ),
            ],
          ),
          const SizedBox(height: 16),
          Text('Period', style: Theme.of(context).textTheme.labelLarge),
          const SizedBox(height: 4),
          Text(describePeriod(_draft)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ActionChip(
                label: const Text('This month'),
                onPressed: () => _setRange(
                  firstOfMonth(now),
                  lastOfMonth(now),
                ),
              ),
              ActionChip(
                label: const Text('Last month'),
                onPressed: () => _setRange(
                  firstOfMonth(lastMonth),
                  lastOfMonth(lastMonth),
                ),
              ),
              ActionChip(
                label: const Text('Last 30 days'),
                onPressed: () => _setRange(
                  DateTime(now.year, now.month, now.day - 29),
                  dateOnly(now),
                ),
              ),
              ActionChip(
                label: const Text('This year'),
                onPressed: () =>
                    _setRange(DateTime(now.year), DateTime(now.year, 12, 31)),
              ),
              ActionChip(
                label: const Text('All time'),
                onPressed: () => _setRange(null, null),
              ),
              ActionChip(
                label: const Text('Custom…'),
                onPressed: _pickCustomRange,
              ),
            ],
          ),
          const SizedBox(height: 16),
          DropdownButtonFormField<String?>(
            key: ValueKey('filter-category-${_draft.categoryId}'),
            initialValue: _draft.categoryId,
            decoration: const InputDecoration(
              labelText: 'Category',
              border: OutlineInputBorder(),
            ),
            items: [
              const DropdownMenuItem<String?>(
                value: null,
                child: Text('Any category'),
              ),
              for (final category in categories)
                DropdownMenuItem<String?>(
                  value: category.id,
                  child: Text(category.name),
                ),
            ],
            onChanged: (value) => setState(() {
              _draft = value == null
                  ? _draft.copyWith(clearCategory: true)
                  : _draft.copyWith(categoryId: value);
            }),
          ),
          const SizedBox(height: 16),
          DropdownButtonFormField<String?>(
            key: ValueKey('filter-account-${_draft.accountId}'),
            initialValue: _draft.accountId,
            decoration: const InputDecoration(
              labelText: 'Account',
              border: OutlineInputBorder(),
            ),
            items: [
              const DropdownMenuItem<String?>(
                value: null,
                child: Text('Any account'),
              ),
              for (final item in accounts)
                DropdownMenuItem<String?>(
                  value: item.account.id,
                  child: Text(item.account.name),
                ),
            ],
            onChanged: (value) => setState(() {
              _draft = value == null
                  ? _draft.copyWith(clearAccount: true)
                  : _draft.copyWith(accountId: value);
            }),
          ),
          const SizedBox(height: 20),
          Row(
            children: [
              TextButton(
                onPressed: () {
                  ref.read(transactionFilterProvider.notifier).reset();
                  Navigator.of(context).pop();
                },
                child: const Text('Reset'),
              ),
              const Spacer(),
              FilledButton(
                onPressed: () {
                  ref.read(transactionFilterProvider.notifier).set(
                      _draft.copyWith(limit: TransactionFilter.defaultLimit));
                  Navigator.of(context).pop();
                },
                child: const Text('Apply'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
