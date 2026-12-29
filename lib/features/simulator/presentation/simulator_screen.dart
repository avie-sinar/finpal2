import 'package:finance_planner/core/database/tables/common.dart';
import 'package:finance_planner/core/dates/local_date.dart';
import 'package:finance_planner/core/money/money.dart';
import 'package:finance_planner/core/widgets/app_card.dart';
import 'package:finance_planner/core/widgets/list_widgets.dart';
import 'package:finance_planner/features/calculators/presentation/calculator_widgets.dart';
import 'package:finance_planner/features/simulator/data/simulator_repository.dart';
import 'package:finance_planner/features/simulator/domain/simulator_engine.dart';
import 'package:finance_planner/features/simulator/domain/simulator_models.dart';
import 'package:finance_planner/features/simulator/presentation/lever_sheet.dart';
import 'package:finance_planner/features/simulator/presentation/scenarios_sheet.dart';
import 'package:finance_planner/features/simulator/presentation/simulator_chart.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// More > What-if simulator: change a few things on top of the real figures
/// and see how the balance would differ. Nothing here touches real records.
class SimulatorScreen extends ConsumerWidget {
  const SimulatorScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final baseline = ref.watch(simulatorBaselineProvider);
    final hasLevers = ref.watch(simLeversProvider).isNotEmpty;
    return Scaffold(
      appBar: AppBar(
        title: const Text('What-if simulator'),
        actions: [
          if (hasLevers)
            IconButton(
              icon: const Icon(Icons.save_outlined),
              tooltip: 'Save this scenario',
              onPressed: () => saveScenarioFlow(context, ref),
            ),
          IconButton(
            icon: const Icon(Icons.folder_open_outlined),
            tooltip: 'Saved scenarios',
            onPressed: () => showScenariosSheet(context),
          ),
        ],
      ),
      body: baseline.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, stack) =>
            const Center(child: Text('The figures could not be loaded.')),
        data: (data) => data.hasData
            ? _Body(baseline: data)
            : const Padding(
                padding: EdgeInsets.all(24),
                child: EmptyState(
                  icon: Icons.science_outlined,
                  title: 'Not enough history yet',
                  message:
                      'The simulator starts from your last three full months '
                      'of income and spending. Add some transactions and '
                      'come back.',
                ),
              ),
      ),
    );
  }
}

class _Body extends ConsumerWidget {
  const _Body({required this.baseline});

  final SimBaseline baseline;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final months = ref.watch(simMonthsProvider);
    final levers = ref.watch(simLeversProvider);
    final currency = baseline.currencyCode;
    final result = simulate(baseline: baseline, levers: levers, months: months);
    final text = Theme.of(context).textTheme;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
      children: [
        ResultRows(
          title:
              'Your usual month (average of the last '
              '${baseline.monthsOfData} with activity)',
          rows: [
            ('Income', formatMoney(baseline.incomeMinor, currency)),
            ('Spending', formatMoney(baseline.expenseMinor, currency)),
            ('Kept', formatMoney(baseline.surplusMinor, currency)),
            (
              'In your $currency accounts now',
              formatMoney(baseline.startBalanceMinor, currency),
            ),
          ],
        ),
        const SizedBox(height: 12),
        SegmentedButton<int>(
          segments: const [
            ButtonSegment(value: 6, label: Text('6 months')),
            ButtonSegment(value: 12, label: Text('12 months')),
            ButtonSegment(value: 24, label: Text('24 months')),
          ],
          selected: {months},
          showSelectedIcon: false,
          onSelectionChanged: (s) =>
              ref.read(simMonthsProvider.notifier).set(s.first),
        ),
        SectionHeader(
          title: 'Changes to try',
          actionLabel: levers.isEmpty ? null : 'Clear',
          onAction: levers.isEmpty
              ? null
              : () => ref.read(simLeversProvider.notifier).clear(),
        ),
        if (levers.isEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              'Nothing yet. Add a change, such as spending less on a '
              'category, a raise, or a new loan.',
              style: text.bodyMedium,
            ),
          ),
        for (final lever in levers)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: AppCard(
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      leverSummary(lever, currency),
                      style: text.bodyMedium,
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close),
                    tooltip: 'Remove this change',
                    onPressed: () =>
                        ref.read(simLeversProvider.notifier).remove(lever.id),
                  ),
                ],
              ),
            ),
          ),
        OutlinedButton.icon(
          onPressed: () async {
            final lever = await showLeverSheet(
              context,
              baseline: baseline,
              months: months,
              id: newId(),
            );
            if (lever != null) ref.read(simLeversProvider.notifier).add(lever);
          },
          icon: const Icon(Icons.add),
          label: const Text('Add a change'),
        ),
        if (levers.isNotEmpty) ...[
          const SectionHeader(title: 'What happens'),
          _Summary(result: result, currency: currency),
          const SizedBox(height: 12),
          _GoalOutcomes(
            outcomes: goalOutcomes(baseline: baseline, levers: levers),
          ),
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SimulatorChart(
                  result: result,
                  exponent: currencyExponent(currency),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Icon(
                      Icons.horizontal_rule,
                      size: 18,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 4),
                    Text('Without changes', style: text.bodySmall),
                    const SizedBox(width: 16),
                    Icon(
                      Icons.horizontal_rule,
                      size: 18,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                    const SizedBox(width: 4),
                    Text('With changes', style: text.bodySmall),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          _MonthTable(result: result, currency: currency),
        ],
        const SizedBox(height: 16),
        Text(
          'This is a projection from your recent averages, not a forecast. '
          'Nothing you try here is saved to your records. Money put into a '
          'goal counts as set aside, so it lowers the balance shown.',
          style: text.bodySmall,
        ),
      ],
    );
  }
}

class _GoalOutcomes extends StatelessWidget {
  const _GoalOutcomes({required this.outcomes});

  final List<GoalOutcome> outcomes;

  @override
  Widget build(BuildContext context) {
    if (outcomes.isEmpty) return const SizedBox.shrink();
    String when(int? months) => months == null
        ? 'Not within 50 years'
        : formatMonthYear(simMonthDate(months));
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: ResultRows(
        title: 'Goals reached',
        rows: [
          for (final outcome in outcomes)
            (
              outcome.goal.name,
              '${outcome.plainMonths == null ? 'Not yet clear' : when(outcome.plainMonths)}'
                  ' → ${when(outcome.changedMonths)}',
            ),
        ],
      ),
    );
  }
}

class _Summary extends StatelessWidget {
  const _Summary({required this.result, required this.currency});

  final SimResult result;
  final String currency;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final monthly = result.monthlyDifferenceMinor;
    final end = result.finalDifferenceMinor;
    final negative = result.firstNegativeMonth(result.changed);
    final plainNegative = result.firstNegativeMonth(result.plain);
    String more(int minor) => minor >= 0
        ? '${formatMoney(minor, currency)} more'
        : '${formatMoney(-minor, currency)} less';
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            monthly == 0
                ? 'These changes do not change what you keep each month.'
                : 'You would keep ${more(monthly)} in an average month.',
            style: text.titleMedium,
          ),
          const SizedBox(height: 6),
          Text(
            'After ${result.months} months you would have ${more(end)} than '
            'without the changes.',
            style: text.bodyMedium,
          ),
          if (negative != null) ...[
            const SizedBox(height: 6),
            Text(
              'The balance would drop below zero in '
              '${formatMonthYear(simMonthDate(negative))}.',
              style: text.bodyMedium?.copyWith(color: scheme.error),
            ),
          ] else if (plainNegative != null) ...[
            const SizedBox(height: 6),
            Text(
              'Without the changes the balance would drop below zero in '
              '${formatMonthYear(simMonthDate(plainNegative))}; with them it '
              'would not.',
              style: text.bodyMedium,
            ),
          ],
        ],
      ),
    );
  }
}

class _MonthTable extends StatelessWidget {
  const _MonthTable({required this.result, required this.currency});

  final SimResult result;
  final String currency;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    TextStyle? style(bool bold) =>
        text.bodySmall?.copyWith(fontWeight: bold ? FontWeight.w600 : null);
    return AppCard(
      child: Column(
        children: [
          Row(
            children: [
              Expanded(child: Text('Month', style: style(true))),
              Expanded(
                child: Text(
                  'Without',
                  textAlign: TextAlign.end,
                  style: style(true),
                ),
              ),
              Expanded(
                child: Text(
                  'With',
                  textAlign: TextAlign.end,
                  style: style(true),
                ),
              ),
            ],
          ),
          const Divider(),
          for (var i = 0; i < result.months; i++)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      formatMonthYear(simMonthDate(result.plain[i].month)),
                      style: style(false),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      formatMoney(result.plain[i].balanceMinor, currency),
                      textAlign: TextAlign.end,
                      style: style(false),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      formatMoney(result.changed[i].balanceMinor, currency),
                      textAlign: TextAlign.end,
                      style: style(false)?.copyWith(
                        color: result.changed[i].balanceMinor < 0
                            ? scheme.error
                            : null,
                      ),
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
