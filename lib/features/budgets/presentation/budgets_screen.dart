import 'package:finance_planner/core/money/money.dart';
import 'package:finance_planner/core/widgets/app_card.dart';
import 'package:finance_planner/core/widgets/category_icons.dart';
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
                padding: EdgeInsets.all(24),
                child: Text(
                  'No budgets yet. Add a limit for a category to see how '
                  'your spending compares.',
                  textAlign: TextAlign.center,
                ),
              )
            else ...[
              _SummaryCard(data),
              const SizedBox(height: 12),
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
    return AppCard(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              left < 0 ? 'Over budget by' : 'Left to spend',
              style: text.labelLarge,
            ),
            MoneyText(_m(left.abs()), style: text.headlineSmall),
            const SizedBox(height: 8),
            LinearProgressIndicator(value: progress),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('Spent', style: text.bodySmall),
                MoneyText(_m(data.totalSpentOnBudgetedMinor)),
              ],
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('Budgeted', style: text.bodySmall),
                MoneyText(_m(data.totalLimitMinor)),
              ],
            ),
            if (data.unbudgetedSpentMinor > 0)
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('Not in any budget', style: text.bodySmall),
                  MoneyText(_m(data.unbudgetedSpentMinor)),
                ],
              ),
          ],
        ),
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
      padding: const EdgeInsets.only(bottom: 8),
      child: AppCard(
        onTap: () =>
            showBudgetEditor(context, view, categoryId: line.categoryId),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  CategoryAvatar(
                    colorValue: label?.colorValue,
                    iconKey: label?.iconKey,
                    size: 36,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(label?.name ?? 'Category', style: text.titleSmall),
                        if (line.isOverride)
                          Text('This month only', style: text.bodySmall),
                      ],
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      MoneyText(_m(remaining.abs())),
                      Text(
                        remaining < 0 ? 'over' : 'left',
                        style: text.bodySmall?.copyWith(color: color),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 8),
              LinearProgressIndicator(
                value: budgetProgress(line),
                color: color,
              ),
              const SizedBox(height: 4),
              Text(
                '${_m(line.spentMinor).toDecimalString()} of '
                '${_m(line.limitMinor).toDecimalString()} '
                '${view.currencyCode} · ${line.status.label}',
                style: text.bodySmall,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
