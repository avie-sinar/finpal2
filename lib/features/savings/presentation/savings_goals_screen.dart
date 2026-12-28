import 'package:finance_planner/app/router/app_router.dart';
import 'package:finance_planner/core/dates/local_date.dart';
import 'package:finance_planner/core/theme/app_style.dart';
import 'package:finance_planner/core/widgets/app_card.dart';
import 'package:finance_planner/core/widgets/list_widgets.dart';
import 'package:finance_planner/features/calculators/presentation/calculator_widgets.dart';
import 'package:finance_planner/features/savings/data/savings_repository.dart';
import 'package:finance_planner/features/savings/domain/savings_models.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// The colour a status is shown in.
Color goalStatusColor(BuildContext context, GoalStatus status) {
  final scheme = Theme.of(context).colorScheme;
  return switch (status) {
    GoalStatus.reached => context.financeColors.income,
    GoalStatus.onTrack => scheme.primary,
    GoalStatus.behind => context.financeColors.warning,
    GoalStatus.overdue => scheme.error,
    GoalStatus.open => scheme.onSurfaceVariant,
  };
}

/// The colour chosen for a goal, or the theme's primary colour.
Color goalColor(BuildContext context, GoalSummary goal) =>
    goal.colorValue == null
    ? Theme.of(context).colorScheme.primary
    : Color(goal.colorValue!);

class SavingsGoalsScreen extends ConsumerWidget {
  const SavingsGoalsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final goals = ref.watch(savingsGoalsProvider);
    final archived =
        ref.watch(archivedSavingsGoalsProvider).asData?.value ?? [];
    final today = dateOnly(DateTime.now());
    return Scaffold(
      appBar: AppBar(title: const Text('Savings goals')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => context.push(AppRoutes.savingsNew),
        icon: const Icon(Icons.add),
        label: const Text('New goal'),
      ),
      body: goals.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, stack) =>
            const Center(child: Text('Goals could not be loaded.')),
        data: (list) => ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
          children: [
            if (list.isEmpty)
              const Padding(
                padding: EdgeInsets.only(top: 32),
                child: EmptyState(
                  icon: Icons.flag_outlined,
                  title: 'Save towards something',
                  message:
                      'Make a goal for a holiday, a deposit or a rainy-day '
                      'fund, then add money to it as you save.',
                ),
              )
            else
              for (final goal in list) GoalCard(goal: goal, today: today),
            if (archived.isNotEmpty) ...[
              const SectionHeader(title: 'Archived'),
              for (final goal in archived) GoalCard(goal: goal, today: today),
            ],
          ],
        ),
      ),
    );
  }
}

class GoalCard extends StatelessWidget {
  const GoalCard({required this.goal, required this.today, super.key});

  final GoalSummary goal;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final color = goalColor(context, goal);
    final status = goal.status(today);
    final needed = goal.neededPerMonthMinor(today);
    final date = goal.targetDate;
    final detail = <String>[
      if (date != null) 'By ${formatShortDate(date)}',
      if (needed != null)
        '${formatMoney(needed, goal.currencyCode)} a month needed',
    ].join(' · ');
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: AppCard(
        onTap: () => context.push(AppRoutes.savingsGoal(goal.id)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CategoryTile(
                  colorValue: color.toARGB32(),
                  iconKey: goal.iconKey,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(goal.name, style: text.titleMedium),
                      Text(
                        status.label,
                        style: text.bodySmall?.copyWith(
                          color: goalStatusColor(context, status),
                        ),
                      ),
                    ],
                  ),
                ),
                Text(
                  '${(goal.progress * 100).floor()}%',
                  style: text.titleMedium,
                ),
              ],
            ),
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(
                value: goal.progress,
                minHeight: 8,
                color: color,
                backgroundColor: scheme.surfaceContainerHighest,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              '${formatMoney(goal.savedMinor, goal.currencyCode)} of '
              '${formatMoney(goal.targetMinor, goal.currencyCode)}',
              style: text.bodyMedium,
            ),
            if (detail.isNotEmpty) Text(detail, style: text.bodySmall),
          ],
        ),
      ),
    );
  }
}
