import 'package:finance_planner/app/router/app_router.dart';
import 'package:finance_planner/core/dates/local_date.dart';
import 'package:finance_planner/core/money/money.dart';
import 'package:finance_planner/core/theme/app_style.dart';
import 'package:finance_planner/core/widgets/app_card.dart';
import 'package:finance_planner/core/widgets/list_widgets.dart';
import 'package:finance_planner/core/widgets/menu_group.dart';
import 'package:finance_planner/core/widgets/money_text.dart';
import 'package:finance_planner/features/accounts/data/account_repository.dart';
import 'package:finance_planner/features/budgets/data/budget_repository.dart';
import 'package:finance_planner/features/budgets/domain/budget_calculator.dart';
import 'package:finance_planner/features/commitments/data/commitment_providers.dart';
import 'package:finance_planner/features/commitments/domain/commitment_models.dart';
import 'package:finance_planner/features/commitments/presentation/commitment_format.dart';
import 'package:finance_planner/features/dashboard/data/dashboard_providers.dart';
import 'package:finance_planner/features/dashboard/domain/dashboard_models.dart';
import 'package:finance_planner/features/income/data/income_repository.dart';
import 'package:finance_planner/features/income/domain/income_models.dart';
import 'package:finance_planner/features/savings/data/savings_repository.dart';
import 'package:finance_planner/features/savings/domain/savings_models.dart';
import 'package:finance_planner/features/savings/presentation/savings_goals_screen.dart';
import 'package:finance_planner/features/transactions/data/transaction_providers.dart';
import 'package:finance_planner/features/transactions/presentation/transaction_tile.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// The home tab: this month at a glance, what is due, budgets, where the
/// money went, account balances and the latest transactions. Cards and rows
/// share the look of the More page.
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
    final income = ref.watch(expectedIncomeProvider).asData?.value ?? const [];
    final goal = nearestGoal(
      ref.watch(savingsGoalsProvider).asData?.value ?? const [],
    );
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final gap = context.appStyle.space(16);

    return Scaffold(
      appBar: AppBar(title: const Text('Dashboard')),
      body: ListView(
        padding: EdgeInsets.fromLTRB(gap, gap / 2, gap, 96),
        children: [
          summary.when(
            loading: () => const AppCard(
              child: SizedBox(
                height: 120,
                child: Center(child: CircularProgressIndicator()),
              ),
            ),
            error: (e, s) =>
                const AppCard(child: Text('Totals could not be loaded.')),
            data: (data) => _HeroCard(month: month, summary: data),
          ),
          if (dueSoon.isNotEmpty) ...[
            SectionHeader(
              title: 'Due soon',
              actionLabel: 'See all',
              onAction: () => context.push(AppRoutes.commitments),
            ),
            MenuGroup(
              dividerIndent: RowTile.dividerIndent,
              children: [for (final item in dueSoon) _DueSoonRow(item)],
            ),
          ],
          if (income.isNotEmpty) ...[
            SectionHeader(
              title: 'Expected income',
              actionLabel: 'See all',
              onAction: () => context.push(AppRoutes.incomes),
            ),
            MenuGroup(
              dividerIndent: RowTile.dividerIndent,
              children: [for (final item in income) _IncomeRow(item)],
            ),
          ],
          if (budgets != null && budgets.data.lines.isNotEmpty) ...[
            SizedBox(height: gap),
            _BudgetCard(budgets),
          ],
          if (goal != null) ...[
            SectionHeader(
              title: 'Savings goal',
              actionLabel: 'See all',
              onAction: () => context.push(AppRoutes.savings),
            ),
            GoalCard(goal: goal, today: dateOnly(DateTime.now())),
          ],
          const SectionHeader(title: 'Where it went'),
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
                      style: text.bodyMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    )
                  : Column(
                      children: [for (final item in items) _SpendRow(item)],
                    ),
            ),
          ),
          const SectionHeader(title: 'Accounts'),
          accounts.when(
            loading: () => const AppCard(
              child: SizedBox(
                height: 48,
                child: Center(child: CircularProgressIndicator()),
              ),
            ),
            error: (e, s) =>
                const AppCard(child: Text('Accounts could not be loaded.')),
            data: (items) {
              final active = [
                for (final i in items)
                  if (!i.account.isArchived) i,
              ];
              if (active.isEmpty) {
                return const AppCard(child: Text('No accounts yet.'));
              }
              return MenuGroup(
                dividerIndent: RowTile.dividerIndent,
                children: [
                  for (final item in active)
                    RowTile(
                      leading: IconTile(
                        icon: Icons.account_balance_wallet_outlined,
                        color: scheme.primary,
                        size: 40,
                      ),
                      title: item.account.name,
                      trailing: MoneyText(
                        item.balance,
                        style: text.titleMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                        tone: item.balance.isNegative
                            ? MoneyTone.expense
                            : MoneyTone.neutral,
                      ),
                    ),
                ],
              );
            },
          ),
          SectionHeader(
            title: 'Latest transactions',
            actionLabel: 'See all',
            onAction: () => context.go(AppRoutes.transactions),
          ),
          recent.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, s) => const Text('Transactions could not be loaded.'),
            data: (items) => items.isEmpty
                ? AppCard(
                    child: Column(
                      children: [
                        Text('Nothing recorded yet.', style: text.bodyMedium),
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
                : MenuGroup(
                    dividerIndent: RowTile.dividerIndent,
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

/// The big card at the top: what is left this month, with income and spending
/// beneath it.
class _HeroCard extends StatelessWidget {
  const _HeroCard({required this.month, required this.summary});

  final DateTime month;
  final MonthSummary summary;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final radius = context.appStyle.radius;
    final onHero = scheme.onPrimary;
    final soft = onHero.withValues(alpha: 0.78);
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            scheme.primary,
            Color.lerp(scheme.primary, Colors.black, 0.28)!,
          ],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            formatMonthYear(month),
            style: text.labelLarge?.copyWith(color: soft),
          ),
          const SizedBox(height: 12),
          Text(
            'Left this month',
            style: text.bodyMedium?.copyWith(color: soft),
          ),
          const SizedBox(height: 2),
          MoneyText(
            summary.net,
            style: text.headlineMedium?.copyWith(
              color: onHero,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: _HeroStat(
                  icon: Icons.south_west,
                  label: 'Income',
                  money: summary.income,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _HeroStat(
                  icon: Icons.north_east,
                  label: 'Spent',
                  money: summary.expense,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _HeroStat extends StatelessWidget {
  const _HeroStat({
    required this.icon,
    required this.label,
    required this.money,
  });

  final IconData icon;
  final String label;
  final Money money;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: scheme.onPrimary.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Icon(icon, size: 18, color: scheme.onPrimary),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: text.bodySmall?.copyWith(
                    color: scheme.onPrimary.withValues(alpha: 0.78),
                  ),
                ),
                MoneyText(
                  money,
                  style: text.titleSmall?.copyWith(
                    color: scheme.onPrimary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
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
    final tone = over > 0
        ? scheme.error
        : near > 0
        ? context.financeColors.warning
        : const Color(0xFFF59E0B);
    return AppCard(
      onTap: () => context.push(AppRoutes.budgets),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              IconTile(icon: Icons.pie_chart_outline, color: tone, size: 40),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Budgets', style: text.titleMedium),
                    Text(
                      warning,
                      style: text.bodySmall?.copyWith(
                        color: over > 0
                            ? scheme.error
                            : scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right, color: scheme.onSurfaceVariant),
            ],
          ),
          const SizedBox(height: 14),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 8,
              color: tone,
              backgroundColor: tone.withValues(alpha: 0.15),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(left < 0 ? 'Over by' : 'Left', style: text.bodySmall),
              MoneyText(Money(left.abs(), currencyCode: view.currencyCode)),
            ],
          ),
        ],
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
    return RowTile(
      leading: IconTile(icon: statusIcon(item.status), color: color, size: 40),
      title: item.name,
      subtitle: '${item.status.label} · ${formatShortDate(item.dueDate)}',
      subtitleColor: color,
      trailing: MoneyText(
        Money(item.outstandingMinor, currencyCode: item.currencyCode),
        style: Theme.of(
          context,
        ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
      ),
      onTap: () => context.push(AppRoutes.commitment(item.commitmentId)),
    );
  }
}

class _IncomeRow extends StatelessWidget {
  const _IncomeRow(this.item);

  final ExpectedIncome item;

  @override
  Widget build(BuildContext context) {
    final color = item.received
        ? const Color(0xFF10B981)
        : Theme.of(context).colorScheme.onSurfaceVariant;
    return RowTile(
      leading: IconTile(
        icon: item.received ? Icons.check_circle : Icons.savings,
        color: const Color(0xFF10B981),
        size: 40,
      ),
      title: item.name,
      subtitle:
          '${item.received ? 'Received' : 'Expected'} · '
          '${formatShortDate(item.dueDate)}',
      subtitleColor: color,
      trailing: MoneyText(
        Money(item.amountMinor, currencyCode: item.currencyCode),
        style: Theme.of(
          context,
        ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
      ),
      onTap: () => context.push(AppRoutes.income(item.incomeId)),
    );
  }
}

class _SpendRow extends StatelessWidget {
  const _SpendRow(this.spend);

  final CategorySpend spend;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = spend.colorValue == null
        ? scheme.outline
        : Color(spend.colorValue!);
    final percent = (spend.shareBasisPoints / 100).round();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          CategoryTile(
            colorValue: spend.colorValue,
            iconKey: spend.iconKey,
            size: 36,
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
                const SizedBox(height: 6),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: (spend.shareBasisPoints / 10000)
                        .clamp(0.0, 1.0)
                        .toDouble(),
                    color: color,
                    backgroundColor: color.withValues(alpha: 0.15),
                    minHeight: 6,
                    semanticsLabel: '${spend.name}, $percent percent',
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
