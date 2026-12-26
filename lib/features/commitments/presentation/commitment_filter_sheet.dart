import 'package:finance_planner/core/widgets/picker_field.dart';
import 'package:finance_planner/features/accounts/data/account_repository.dart';
import 'package:finance_planner/features/categories/data/category_repository.dart';
import 'package:finance_planner/features/categories/domain/category.dart';
import 'package:finance_planner/features/categories/presentation/category_field.dart';
import 'package:finance_planner/features/commitments/data/commitment_providers.dart';
import 'package:finance_planner/features/commitments/domain/commitment_filter.dart';
import 'package:finance_planner/features/commitments/domain/recurrence.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Filters for the commitments list: status, how often, category, account.
class CommitmentFilterSheet extends ConsumerStatefulWidget {
  const CommitmentFilterSheet({super.key});

  @override
  ConsumerState<CommitmentFilterSheet> createState() =>
      _CommitmentFilterSheetState();
}

class _CommitmentFilterSheetState extends ConsumerState<CommitmentFilterSheet> {
  late CommitmentFilter _draft;

  @override
  void initState() {
    super.initState();
    _draft = ref.read(commitmentFilterProvider);
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final categories = [
      for (final category
          in ref.watch(categoriesProvider).value ?? const <FinanceCategory>[])
        if (category.kind != CategoryKind.income) category,
    ];
    final accounts = ref.watch(accountsWithBalancesProvider).value ?? const [];

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        20,
        4,
        20,
        20 + MediaQuery.of(context).viewInsets.bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Filter', style: text.titleLarge),
          const SizedBox(height: 16),
          Text('Status', style: text.labelLarge),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final status in CommitmentStatusFilter.values)
                ChoiceChip(
                  label: Text(status.label),
                  selected: _draft.status == status,
                  onSelected: (_) =>
                      setState(() => _draft = _draft.copyWith(status: status)),
                ),
            ],
          ),
          const SizedBox(height: 16),
          PickerField<CommitmentFrequency>(
            label: 'How often',
            value: _draft.frequency,
            emptyLabel: 'Any frequency',
            options: [
              for (final frequency in CommitmentFrequency.values)
                PickerOption(
                  value: frequency,
                  label: frequency.label,
                  icon: frequency == CommitmentFrequency.oneTime
                      ? Icons.looks_one_outlined
                      : Icons.event_repeat_outlined,
                ),
            ],
            onChanged: (value) => setState(() {
              _draft = value == null
                  ? _draft.copyWith(clearFrequency: true)
                  : _draft.copyWith(frequency: value);
            }),
          ),
          const SizedBox(height: 16),
          CategoryField(
            categories: categories,
            value: _draft.categoryId,
            emptyLabel: 'Any category',
            onChanged: (value) => setState(() {
              _draft = value == null
                  ? _draft.copyWith(clearCategory: true)
                  : _draft.copyWith(categoryId: value);
            }),
          ),
          const SizedBox(height: 16),
          PickerField<String>(
            label: 'Account',
            value: _draft.accountId,
            emptyLabel: 'Any account',
            options: [
              for (final item in accounts)
                PickerOption(
                  value: item.account.id,
                  label: item.account.name,
                  icon: Icons.account_balance_wallet_outlined,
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
                  ref
                      .read(commitmentFilterProvider.notifier)
                      .set(
                        CommitmentFilter(
                          query: ref.read(commitmentFilterProvider).query,
                        ),
                      );
                  Navigator.of(context).pop();
                },
                child: const Text('Reset'),
              ),
              const Spacer(),
              FilledButton(
                onPressed: () {
                  ref.read(commitmentFilterProvider.notifier).set(_draft);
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
