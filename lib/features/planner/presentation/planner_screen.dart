import 'package:finance_planner/app/router/app_router.dart';
import 'package:finance_planner/core/dates/local_date.dart';
import 'package:finance_planner/core/money/money.dart';
import 'package:finance_planner/core/widgets/app_card.dart';
import 'package:finance_planner/core/widgets/feedback.dart';
import 'package:finance_planner/core/widgets/money_text.dart';
import 'package:finance_planner/core/widgets/month_switcher.dart';
import 'package:finance_planner/features/commitments/presentation/commitment_format.dart';
import 'package:finance_planner/features/planner/data/plan_repository.dart';
import 'package:finance_planner/features/planner/presentation/plan_sheets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

class PlannerScreen extends ConsumerWidget {
  const PlannerScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final month = ref.watch(planMonthProvider);
    final view = ref.watch(planMonthViewProvider);
    final data = view.asData?.value;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Planner'),
        actions: [
          IconButton(
            icon: const Icon(Icons.pie_chart_outline),
            tooltip: 'Budgets',
            onPressed: () => context.push(AppRoutes.budgets),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          MonthSwitcher(
            month: month,
            onPrevious: ref.read(planMonthProvider.notifier).previous,
            onNext: ref.read(planMonthProvider.notifier).next,
          ),
          if (view.hasError)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Text('The plan could not be loaded.'),
            )
          else if (data == null)
            const Padding(
              padding: EdgeInsets.all(48),
              child: Center(child: CircularProgressIndicator()),
            )
          else
            ..._sections(context, ref, data),
        ],
      ),
    );
  }

  List<Widget> _sections(BuildContext context, WidgetRef ref, PlanMonthView v) {
    final empty =
        v.figures.salaryMinor == 0 &&
        v.figures.extraIncomeMinor == 0 &&
        v.figures.savingsTargetMinor == 0 &&
        v.figures.investmentTargetMinor == 0 &&
        v.figures.items.isEmpty;
    return [
      PlanSummaryCard(view: v),
      const SizedBox(height: 12),
      if (empty)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: OutlinedButton.icon(
            icon: const Icon(Icons.copy_all_outlined),
            label: const Text('Copy last month\'s plan'),
            onPressed: () async {
              final result = await ref
                  .read(planRepositoryProvider)
                  .copyMonth(
                    from: DateTime(v.month.year, v.month.month - 1),
                    to: v.month,
                  );
              if (!context.mounted) return;
              final text = failureText(result);
              if (text != null) showMessage(context, text);
            },
          ),
        ),
      _FiguresCard(view: v),
      const SizedBox(height: 12),
      _CommitmentsCard(view: v),
      const SizedBox(height: 12),
      _ItemsCard(view: v),
      const SizedBox(height: 12),
      PlanVsActualCard(view: v),
    ];
  }
}

Money _money(PlanMonthView v, int minor) =>
    Money(minor, currencyCode: v.currencyCode);

Widget _row(BuildContext context, String label, Widget value) => Padding(
  padding: const EdgeInsets.symmetric(vertical: 2),
  child: Row(
    mainAxisAlignment: MainAxisAlignment.spaceBetween,
    children: [
      Flexible(
        child: Text(label, style: Theme.of(context).textTheme.bodyMedium),
      ),
      value,
    ],
  ),
);

class PlanSummaryCard extends StatelessWidget {
  const PlanSummaryCard({required this.view, super.key});

  final PlanMonthView view;

  @override
  Widget build(BuildContext context) {
    final s = view.summary;
    final text = Theme.of(context).textTheme;
    return AppCard(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              s.isOverPlanned ? 'Over planned by' : 'Left to spend',
              style: text.labelLarge,
            ),
            MoneyText(
              _money(view, s.leftMinor.abs()),
              tone: s.isOverPlanned ? MoneyTone.expense : MoneyTone.neutral,
              style: text.headlineSmall,
            ),
            const SizedBox(height: 8),
            _row(context, 'Income', MoneyText(_money(view, s.incomeMinor))),
            _row(
              context,
              'Commitments still to pay',
              MoneyText(_money(view, s.commitmentsMinor)),
            ),
            _row(
              context,
              'Planned expenses',
              MoneyText(_money(view, s.plannedMinor)),
            ),
            _row(
              context,
              'Savings and investments',
              MoneyText(_money(view, s.targetsMinor)),
            ),
            if (s.excludedCommitments > 0)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  '${s.excludedCommitments} commitment(s) in another currency '
                  'are not counted.',
                  style: text.bodySmall,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _FiguresCard extends StatelessWidget {
  const _FiguresCard({required this.view});

  final PlanMonthView view;

  @override
  Widget build(BuildContext context) {
    final f = view.figures;
    return AppCard(
      onTap: () => showFiguresSheet(context, view),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Income and targets',
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                ),
                const Icon(Icons.edit_outlined, size: 18),
              ],
            ),
            const SizedBox(height: 8),
            _row(context, 'Salary', MoneyText(_money(view, f.salaryMinor))),
            _row(
              context,
              'Extra income',
              MoneyText(_money(view, f.extraIncomeMinor)),
            ),
            _row(
              context,
              'Savings target',
              MoneyText(_money(view, f.savingsTargetMinor)),
            ),
            _row(
              context,
              'Investment target',
              MoneyText(_money(view, f.investmentTargetMinor)),
            ),
          ],
        ),
      ),
    );
  }
}

class _CommitmentsCard extends StatelessWidget {
  const _CommitmentsCard({required this.view});

  final PlanMonthView view;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return AppCard(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Commitments due', style: text.titleSmall),
            const SizedBox(height: 4),
            if (view.commitments.isEmpty)
              Text('Nothing left to pay this month.', style: text.bodySmall),
            for (final c in view.commitments)
              ListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: Text(c.name),
                subtitle: Text(
                  c.inDefaultCurrency
                      ? formatShortDate(c.dueDate)
                      : '${formatShortDate(c.dueDate)} · other currency, '
                            'not counted',
                ),
                trailing: c.inDefaultCurrency
                    ? MoneyText(_money(view, c.outstandingMinor))
                    : null,
                onTap: () => context.push(AppRoutes.commitment(c.commitmentId)),
              ),
          ],
        ),
      ),
    );
  }
}

class _ItemsCard extends StatelessWidget {
  const _ItemsCard({required this.view});

  final PlanMonthView view;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return AppCard(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Planned expenses', style: text.titleSmall),
            const SizedBox(height: 4),
            if (view.figures.items.isEmpty)
              Text(
                'Add what you expect to spend besides commitments, such as '
                'groceries or fuel.',
                style: text.bodySmall,
              ),
            for (final item in view.figures.items)
              ListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: Text(item.name),
                trailing: MoneyText(_money(view, item.amountMinor)),
                onTap: () => showItemSheet(context, view, item: item),
              ),
            TextButton.icon(
              onPressed: () => showItemSheet(context, view),
              icon: const Icon(Icons.add),
              label: const Text('Add planned expense'),
            ),
          ],
        ),
      ),
    );
  }
}

class PlanVsActualCard extends StatelessWidget {
  const PlanVsActualCard({required this.view, super.key});

  final PlanMonthView view;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final s = view.summary;
    final plannedSpending =
        s.commitmentsMinor + view.paidCommitmentsMinor + s.plannedMinor;
    final spendVar = view.comparison.spendingVarianceMinor;
    final incomeVar = view.comparison.incomeVarianceMinor;
    return AppCard(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Plan against what happened', style: text.titleSmall),
            const SizedBox(height: 8),
            _row(
              context,
              'Income: planned',
              MoneyText(_money(view, s.incomeMinor)),
            ),
            _row(
              context,
              'Income: actual',
              MoneyText(_money(view, view.actualIncomeMinor)),
            ),
            _row(
              context,
              'Spending: planned',
              MoneyText(_money(view, plannedSpending)),
            ),
            _row(
              context,
              'Spending: actual',
              MoneyText(_money(view, view.actualSpentMinor)),
            ),
            const SizedBox(height: 8),
            Text(
              _sentence(
                spendVar,
                under: 'Spending is under plan by',
                over: 'Spending is over plan by',
                even: 'Spending matches the plan.',
                view: view,
              ),
              style: text.bodySmall,
            ),
            Text(
              _sentence(
                incomeVar,
                under: 'Income is below plan by',
                over: 'Income is above plan by',
                even: 'Income matches the plan.',
                view: view,
                positiveIsOver: true,
              ),
              style: text.bodySmall,
            ),
          ],
        ),
      ),
    );
  }

  /// [variance] positive is "good" for spending (under plan) and for income
  /// (above plan); [positiveIsOver] flips which wording goes with it.
  String _sentence(
    int variance, {
    required String under,
    required String over,
    required String even,
    required PlanMonthView view,
    bool positiveIsOver = false,
  }) {
    if (variance == 0) return even;
    final amount = _money(view, variance.abs()).toDecimalString();
    final positiveText = positiveIsOver ? over : under;
    final negativeText = positiveIsOver ? under : over;
    return '${variance > 0 ? positiveText : negativeText} '
        '$amount ${view.currencyCode}.';
  }
}
