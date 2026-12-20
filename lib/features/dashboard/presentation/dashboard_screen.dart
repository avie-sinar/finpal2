import 'package:finance_planner/app/router/app_router.dart';
import 'package:finance_planner/core/dates/local_date.dart';
import 'package:finance_planner/core/money/money.dart';
import 'package:finance_planner/core/theme/app_style.dart';
import 'package:finance_planner/core/widgets/app_card.dart';
import 'package:finance_planner/core/widgets/category_icons.dart';
import 'package:finance_planner/core/widgets/money_text.dart';
import 'package:finance_planner/features/accounts/data/account_repository.dart';
import 'package:finance_planner/features/budgets/data/budget_repository.dart';
import 'package:finance_planner/features/budgets/domain/budget_calculator.dart';
import 'package:finance_planner/features/commitments/data/commitment_providers.dart';
import 'package:finance_planner/features/commitments/domain/commitment_models.dart';
import 'package:finance_planner/features/commitments/presentation/commitment_format.dart';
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
    final dueSoon = ref.watch(dueSoonProvider).asData?.value ?? const [];
    final budgets = ref.watch(currentBudgetViewProvider).asData?.value;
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
          if (dueSoon.isNotEmpty) ...[
            SizedBox(height: gap),
            Row(
              children: [
                Text('Due soon', style: text.titleMedium),
                const Spacer(),
                TextButton(
                  onPressed: () => context.push(AppRoutes.commitments),
                  child: const Text('See all'),
                ),
              ],
            ),
            AppCard(
              child: Column(
                children: [for (final item in dueSoon) _DueSoonRow(item)],
              ),
            ),
          ],
          if (budgets != null && budgets.data.lines.isNotEmpty) ...[
            SizedBox(height: gap),
            _BudgetCard(budgets),
          ],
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

class _BudgetCard extends StatelessWidget {
  const _BudgetCard(this.view);

  final BudgetMonthView view;

  @override
  Widget build(BuildContext context) {
    final data = view.data;
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final near = data.lines.where((l) => l.status == BudgetStatus.near).length;
    final over = data.overCount;
    final left = data.totalRemainingMinor;
    final progress = data.totalLimitMinor == 0
        ? 0.0
        : (data.totalSpentOnBudgetedMinor / data.totalLimitMinor)
            .clamp(0, 1)
            .toDouble();
    final warning = over > 0
        ? '$over over budget'
        : near > 0
            ? '$near near the limit'
            : 'All on track';
    return AppCard(
      onTap: () => context.push(AppRoutes.budgets),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text('Budgets', style: text.titleSmall),
                const Spacer(),
                Text(
                  warning,
                  style: text.bodySmall?.copyWith(
                    color: over > 0 ? scheme.error : null,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            LinearProgressIndicator(value: progress),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(left < 0 ? 'Over by' : 'Left', style: text.bodySmall),
                MoneyText(
                  Money(left.abs(), currencyCode: view.currencyCode),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _DueSoonRow extends StatelessWidget {
  const _DueSoonRow(this.item);

  final DueSoonItem item;

  @override
  Widget build(BuildContext context) {
    final color = statusColor(context, item.status);
    return ListTile(
      contentPadding: EdgeInsets.zero,
      dense: true,
      leading: Icon(statusIcon(item.status), color: color),
      title: Text(item.name),
      subtitle: Text(
        '${item.status.label} · ${formatShortDate(item.dueDate)}',
        style: TextStyle(color: color),
      ),
      trailing: MoneyText(
        Money(item.outstandingMinor, currencyCode: item.currencyCode),
      ),
      onTap: () => context.push(AppRoutes.commitment(item.commitmentId)),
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
