import 'dart:math';

import 'package:finance_planner/app/router/app_router.dart';
import 'package:finance_planner/core/dates/local_date.dart';
import 'package:finance_planner/core/theme/app_style.dart';
import 'package:finance_planner/core/widgets/app_card.dart';
import 'package:finance_planner/core/widgets/feedback.dart';
import 'package:finance_planner/core/widgets/list_widgets.dart';
import 'package:finance_planner/features/calculators/presentation/calculator_widgets.dart';
import 'package:finance_planner/features/savings/data/savings_repository.dart';
import 'package:finance_planner/features/savings/domain/savings_models.dart';
import 'package:finance_planner/features/savings/presentation/deposit_sheet.dart';
import 'package:finance_planner/features/savings/presentation/savings_goals_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

enum _GoalMenu { edit, archive, delete }

class GoalDetailScreen extends ConsumerWidget {
  const GoalDetailScreen({required this.goalId, super.key});

  final String goalId;

  Future<void> _delete(BuildContext context, WidgetRef ref) async {
    final ok = await confirmAction(
      context,
      title: 'Delete this goal?',
      message: 'The goal and everything added to it will be removed.',
      confirmLabel: 'Delete',
    );
    if (!ok || !context.mounted) return;
    await ref.read(savingsRepositoryProvider).deleteGoal(goalId);
    if (context.mounted) context.pop();
  }

  Future<void> _archive(
    BuildContext context,
    WidgetRef ref,
    GoalSummary goal,
  ) async {
    await ref
        .read(savingsRepositoryProvider)
        .setArchived(goalId, archived: !goal.isArchived);
    if (context.mounted && !goal.isArchived) context.pop();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final goalAsync = ref.watch(savingsGoalProvider(goalId));
    final goal = goalAsync.asData?.value;
    final deposits =
        ref.watch(goalDepositsProvider(goalId)).asData?.value ?? [];
    return Scaffold(
      appBar: AppBar(
        title: Text(goal?.name ?? 'Goal'),
        actions: [
          if (goal != null)
            PopupMenuButton<_GoalMenu>(
              onSelected: (choice) {
                switch (choice) {
                  case _GoalMenu.edit:
                    context.push(AppRoutes.savingsEdit(goalId));
                  case _GoalMenu.archive:
                    _archive(context, ref, goal);
                  case _GoalMenu.delete:
                    _delete(context, ref);
                }
              },
              itemBuilder: (_) => [
                const PopupMenuItem(value: _GoalMenu.edit, child: Text('Edit')),
                PopupMenuItem(
                  value: _GoalMenu.archive,
                  child: Text(goal.isArchived ? 'Bring back' : 'Archive'),
                ),
                const PopupMenuItem(
                  value: _GoalMenu.delete,
                  child: Text('Delete'),
                ),
              ],
            ),
        ],
      ),
      body: goalAsync.isLoading && goal == null
          ? const Center(child: CircularProgressIndicator())
          : goal == null
          ? const Center(child: Text('This goal no longer exists.'))
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
              children: [
                _Summary(goal: goal),
                const SizedBox(height: 12),
                if (!goal.isArchived)
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: () => showDepositSheet(
                            context,
                            goal: goal,
                            withdraw: false,
                          ),
                          icon: const Icon(Icons.add),
                          label: const Text('Add money'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: goal.savedMinor <= 0
                              ? null
                              : () => showDepositSheet(
                                  context,
                                  goal: goal,
                                  withdraw: true,
                                ),
                          icon: const Icon(Icons.remove),
                          label: const Text('Take out'),
                        ),
                      ),
                    ],
                  ),
                _Outlook(goal: goal),
                const SectionHeader(title: 'History'),
                if (deposits.isEmpty && goal.startMinor == 0)
                  const Padding(
                    padding: EdgeInsets.all(16),
                    child: Text('Nothing added yet.'),
                  ),
                for (final deposit in deposits)
                  _DepositRow(goal: goal, deposit: deposit),
                if (goal.startMinor > 0)
                  RowTile(
                    leading: const Icon(Icons.flag_outlined),
                    title: 'Started with',
                    subtitle: formatShortDate(goal.startedOn),
                    trailing: Text(
                      formatMoney(goal.startMinor, goal.currencyCode),
                    ),
                  ),
                if (goal.note != null) ...[
                  const SectionHeader(title: 'Note'),
                  Text(goal.note!),
                ],
              ],
            ),
    );
  }
}

class _Summary extends StatelessWidget {
  const _Summary({required this.goal});

  final GoalSummary goal;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final color = goalColor(context, goal);
    final today = dateOnly(DateTime.now());
    final status = goal.status(today);
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            formatMoney(goal.savedMinor, goal.currencyCode),
            style: text.headlineMedium,
          ),
          Text(
            'of ${formatMoney(goal.targetMinor, goal.currencyCode)}',
            style: text.bodyMedium,
          ),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: goal.progress,
              minHeight: 10,
              color: color,
              backgroundColor: Theme.of(
                context,
              ).colorScheme.surfaceContainerHighest,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Text(
                status.label,
                style: text.bodyMedium?.copyWith(
                  color: goalStatusColor(context, status),
                ),
              ),
              const Spacer(),
              if (!goal.isReached)
                Text(
                  '${formatMoney(goal.remainingMinor, goal.currencyCode)} to go',
                  style: text.bodyMedium,
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Outlook extends StatelessWidget {
  const _Outlook({required this.goal});

  final GoalSummary goal;

  @override
  Widget build(BuildContext context) {
    if (goal.isReached) return const SizedBox.shrink();
    final today = dateOnly(DateTime.now());
    final needed = goal.neededPerMonthMinor(today);
    final finish = goal.projectedFinish(today);
    final date = goal.targetDate;
    final rows = <(String, String)>[
      if (date != null) ('Target date', formatShortDate(date)),
      if (needed != null)
        ('Needed each month', formatMoney(needed, goal.currencyCode)),
      (
        'Saved each month so far',
        formatMoney(max(0, goal.paceMinorPerMonth(today)), goal.currencyCode),
      ),
      (
        'At this pace',
        finish == null ? 'Not yet clear' : formatShortDate(finish),
      ),
    ];
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: ResultRows(rows: rows),
    );
  }
}

class _DepositRow extends ConsumerWidget {
  const _DepositRow({required this.goal, required this.deposit});

  final GoalSummary goal;
  final GoalDeposit deposit;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final out = deposit.isWithdrawal;
    final amount = formatMoney(deposit.amountMinor.abs(), goal.currencyCode);
    final colors = context.financeColors;
    return RowTile(
      leading: Icon(
        out ? Icons.arrow_upward : Icons.arrow_downward,
        color: out ? colors.expense : colors.income,
      ),
      title: out ? 'Taken out' : 'Added',
      subtitle: [
        formatShortDate(deposit.date),
        if (deposit.note != null) deposit.note!,
      ].join(' · '),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('${out ? '-' : '+'}$amount'),
          IconButton(
            icon: const Icon(Icons.delete_outline),
            tooltip: 'Remove this entry',
            onPressed: () async {
              final ok = await confirmAction(
                context,
                title: 'Remove this entry?',
                message: 'The goal will go back to what it was before.',
                confirmLabel: 'Remove',
              );
              if (!ok || !context.mounted) return;
              final result = await ref
                  .read(savingsRepositoryProvider)
                  .deleteDeposit(deposit.id);
              if (!context.mounted) return;
              result.when(
                ok: (_) {},
                err: (failure) => showMessage(
                  context,
                  failure.message,
                  kind: MessageKind.error,
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}
