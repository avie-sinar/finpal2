import 'package:finance_planner/app/router/app_router.dart';
import 'package:finance_planner/core/dates/local_date.dart';
import 'package:finance_planner/core/theme/app_style.dart';
import 'package:finance_planner/core/widgets/app_card.dart';
import 'package:finance_planner/core/widgets/category_icons.dart';
import 'package:finance_planner/core/widgets/money_text.dart';
import 'package:finance_planner/features/accounts/data/account_repository.dart';
import 'package:finance_planner/features/dashboard/data/dashboard_providers.dart';
import 'package:finance_planner/features/dashboard/domain/dashboard_models.dart';
import 'package:finance_planner/features/transactions/data/transaction_providers.dart';
import 'package:finance_planner/features/transactions/presentation/transaction_tile.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// Minimal Phase 2 dashboard: this month's totals, top spending, account
/// balances and the latest transactions. Charts and comparisons arrive with
/// the reports in Phase 6.
class DashboardScreen extends ConsumerWidget {
  const DashboardScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final month = ref.watch(dashboardMonthProvider);
    final summary = ref.watch(monthSummaryProvider);
    final top = ref.watch(topExpenseCategoriesProvider);
    final accounts = ref.watch(accountsWithBalancesProvider);
    final recent = ref.watch(recentTransactionsProvider);
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final gap = context.appStyle.space(16);

    return Scaffold(
      appBar: AppBar(title: const Text('Dashboard')),
      body: ListView(
        padding: EdgeInsets.fromLTRB(gap, gap, gap, 96),
        children: [
          Text(formatMonthYear(month), style: text.titleMedium),
          SizedBox(height: gap / 2),
          AppCard(
            child: summary.when(
              loading: () => const SizedBox(
                height: 72,
                child: Center(child: CircularProgressIndicator()),
              ),
              error: (e, s) => const Text('Totals could not be loaded.'),
              data: (data) => Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _SummaryRow(
                    label: 'Income',
                    child: MoneyText(data.income, tone: MoneyTone.income),
                  ),
                  const SizedBox(height: 8),
                  _SummaryRow(
                    label: 'Spent',
                    child: MoneyText(data.expense, tone: MoneyTone.expense),
                  ),
                  const Divider(height: 24),
                  _SummaryRow(
                    label: 'Left this month',
                    child: MoneyText(
                      data.net,
                      style: text.titleMedium,
                      tone: data.net.isNegative
                          ? MoneyTone.expense
                          : MoneyTone.neutral,
                    ),
                  ),
                ],
              ),
            ),
          ),
          SizedBox(height: gap),
          Text('Where it went', style: text.titleMedium),
          SizedBox(height: gap / 2),
          AppCard(
            child: top.when(
              loading: () => const SizedBox(
                height: 48,
                child: Center(child: CircularProgressIndicator()),
              ),
              error: (e, s) => const Text('Spending could not be loaded.'),
              data: (items) => items.isEmpty
                  ? Text(
                      'No spending recorded this month.',
                      style: text.bodyMedium?.copyWith(color: scheme.outline),
                    )
                  : Column(
                      children: [for (final item in items) _SpendRow(item)],
                    ),
            ),
          ),
          SizedBox(height: gap),
          Text('Accounts', style: text.titleMedium),
          SizedBox(height: gap / 2),
          AppCard(
            child: accounts.when(
              loading: () => const SizedBox(
                height: 48,
                child: Center(child: CircularProgressIndicator()),
              ),
              error: (e, s) => const Text('Accounts could not be loaded.'),
              data: (items) {
                final active = [
                  for (final i in items)
                    if (!i.account.isArchived) i,
                ];
                if (active.isEmpty) return const Text('No accounts yet.');
                return Column(
                  children: [
                    for (final item in active)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: _SummaryRow(
                          label: item.account.name,
                          child: MoneyText(
                            item.balance,
                            tone: item.balance.isNegative
                                ? MoneyTone.expense
                                : MoneyTone.neutral,
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
          SizedBox(height: gap),
          Row(
            children: [
              Text('Latest transactions', style: text.titleMedium),
              const Spacer(),
              TextButton(
                onPressed: () => context.go(AppRoutes.transactions),
                child: const Text('See all'),
              ),
            ],
          ),
          recent.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, s) => const Text('Transactions could not be loaded.'),
            data: (items) => items.isEmpty
                ? AppCard(
                    child: Column(
                      children: [
                        Text(
                          'Nothing recorded yet.',
                          style: text.bodyMedium,
                        ),
                        const SizedBox(height: 12),
                        FilledButton.icon(
                          onPressed: () =>
                              context.push(AppRoutes.addTransaction),
                          icon: const Icon(Icons.add),
                          label: const Text('Add your first transaction'),
                        ),
                      ],
                    ),
                  )
                : Column(
                    children: [
                      for (final tx in items)
                        TransactionTile(
                          transaction: tx,
                          onTap: () =>
                              context.push(AppRoutes.editTransaction(tx.id)),
                        ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

class _SummaryRow extends StatelessWidget {
  const _SummaryRow({required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(child: Text(label)),
        child,
      ],
    );
  }
}

class _SpendRow extends StatelessWidget {
  const _SpendRow(this.spend);

  final CategorySpend spend;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color =
        spend.colorValue == null ? scheme.outline : Color(spend.colorValue!);
    final percent = (spend.shareBasisPoints / 100).round();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          CategoryAvatar(
            colorValue: spend.colorValue,
            iconKey: spend.iconKey,
            size: 32,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(child: Text(spend.name)),
                    MoneyText(spend.amount),
                  ],
                ),
                const SizedBox(height: 4),
                LinearProgressIndicator(
                  value: (spend.shareBasisPoints / 10000)
                      .clamp(0.0, 1.0)
                      .toDouble(),
                  color: color,
                  backgroundColor: color.withValues(alpha: 0.15),
                  minHeight: 6,
                  semanticsLabel: '${spend.name}, $percent percent',
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
