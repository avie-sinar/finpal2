import 'package:finance_planner/core/money/money.dart';
import 'package:finance_planner/core/widgets/app_card.dart';
import 'package:finance_planner/core/widgets/list_widgets.dart';
import 'package:finance_planner/core/widgets/money_text.dart';
import 'package:finance_planner/core/widgets/month_switcher.dart';
import 'package:finance_planner/features/budgets/data/budget_repository.dart';
import 'package:finance_planner/features/budgets/domain/budget_calculator.dart';
import 'package:finance_planner/features/budgets/presentation/budget_editor_sheet.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

Color budgetStatusColor(BuildContext context, BudgetStatus status) {
  final scheme = Theme.of(context).colorScheme;
  return switch (status) {
    BudgetStatus.ok => scheme.primary,
    BudgetStatus.near => scheme.tertiary,
    BudgetStatus.over => scheme.error,
  };
}

/// Progress from 0 to 1, full when at or over the limit.
double budgetProgress(BudgetLine line) {
  final used = line.usedBasisPoints;
  if (used == null) return line.spentMinor > 0 ? 1 : 0;
  return (used / 10000).clamp(0, 1).toDouble();
}

class BudgetsScreen extends ConsumerWidget {
  const BudgetsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final month = ref.watch(budgetMonthProvider);
    final view = ref.watch(budgetMonthViewProvider);
    final data = view.asData?.value;
    return Scaffold(
      appBar: AppBar(title: const Text('Budgets')),
      floatingActionButton: data == null
          ? null
          : FloatingActionButton.extended(
              onPressed: () => showBudgetEditor(context, data),
              icon: const Icon(Icons.add),
              label: const Text('Add budget'),
            ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
        children: [
          MonthSwitcher(
            month: month,
            onPrevious: ref.read(budgetMonthProvider.notifier).previous,
            onNext: ref.read(budgetMonthProvider.notifier).next,
          ),
          if (view.hasError)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Text('Budgets could not be loaded.'),
            )
          else if (data == null)
            const Padding(
              padding: EdgeInsets.all(48),
              child: Center(child: CircularProgressIndicator()),
            )
          else ...[
            if (data.data.lines.isEmpty)
              const Padding(
                padding: EdgeInsets.only(top: 32),
                child: EmptyState(
                  icon: Icons.pie_chart_outline,
                  title: 'Set your first budget',
                  message:
                      'No budgets yet. Add a limit for a category to see how '
                      'your spending compares.',
                ),
              )
            else ...[
              _SummaryCard(data),
              const SizedBox(height: 16),
              for (final line in data.data.lines)
                _BudgetLineCard(view: data, line: line),
            ],
          ],
        ],
      ),
    );
  }
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard(this.view);

  final BudgetMonthView view;

  Money _m(int minor) => Money(minor, currencyCode: view.currencyCode);

  @override
  Widget build(BuildContext context) {
    final data = view.data;
    final text = Theme.of(context).textTheme;
    final left = data.totalRemainingMinor;
    final progress = data.totalLimitMinor == 0
        ? 0.0
        : (data.totalSpentOnBudgetedMinor / data.totalLimitMinor)
              .clamp(0, 1)
              .toDouble();
    final scheme = Theme.of(context).colorScheme;
    final onHero = scheme.onPrimary;
    final soft = onHero.withValues(alpha: 0.78);
    Widget row(String label, Money money) => Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: text.bodyMedium?.copyWith(color: soft)),
          MoneyText(
            money,
            style: text.bodyMedium?.copyWith(
              color: onHero,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
    return HeroSurface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            left < 0 ? 'Over budget by' : 'Left to spend',
            style: text.bodyMedium?.copyWith(color: soft),
          ),
          const SizedBox(height: 2),
          MoneyText(
            _m(left.abs()),
            style: text.headlineMedium?.copyWith(
              color: onHero,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 14),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 8,
              color: onHero,
              backgroundColor: onHero.withValues(alpha: 0.25),
            ),
          ),
          const SizedBox(height: 10),
          row('Spent', _m(data.totalSpentOnBudgetedMinor)),
          row('Budgeted', _m(data.totalLimitMinor)),
          if (data.unbudgetedSpentMinor > 0)
            row('Not in any budget', _m(data.unbudgetedSpentMinor)),
        ],
      ),
    );
  }
}

class _BudgetLineCard extends StatelessWidget {
  const _BudgetLineCard({required this.view, required this.line});

  final BudgetMonthView view;
  final BudgetLine line;

  Money _m(int minor) => Money(minor, currencyCode: view.currencyCode);

  @override
  Widget build(BuildContext context) {
    final label = view.labels[line.categoryId];
    final text = Theme.of(context).textTheme;
    final color = budgetStatusColor(context, line.status);
    final remaining = line.remainingMinor;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: AppCard(
        onTap: () =>
            showBudgetEditor(context, view, categoryId: line.categoryId),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CategoryTile(
                  colorValue: label?.colorValue,
                  iconKey: label?.iconKey,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(label?.name ?? 'Category', style: text.titleMedium),
                      if (line.isOverride)
                        Text('This month only', style: text.bodySmall),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    MoneyText(
                      _m(remaining.abs()),
                      style: text.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      remaining < 0 ? 'over' : 'left',
                      style: text.bodySmall?.copyWith(color: color),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(
                value: budgetProgress(line),
                minHeight: 8,
                color: color,
                backgroundColor: color.withValues(alpha: 0.15),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              '${_m(line.spentMinor).toDecimalString()} of '
              '${_m(line.limitMinor).toDecimalString()} '
              '${view.currencyCode} · ${line.status.label}',
              style: text.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}
