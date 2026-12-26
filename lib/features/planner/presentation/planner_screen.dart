import 'package:finance_planner/app/router/app_router.dart';
import 'package:finance_planner/core/dates/local_date.dart';
import 'package:finance_planner/core/money/money.dart';
import 'package:finance_planner/core/widgets/app_card.dart';
import 'package:finance_planner/core/widgets/feedback.dart';
import 'package:finance_planner/core/widgets/list_widgets.dart';
import 'package:finance_planner/core/widgets/menu_group.dart';
import 'package:finance_planner/core/widgets/money_text.dart';
import 'package:finance_planner/core/widgets/month_switcher.dart';
import 'package:finance_planner/features/commitments/presentation/commitment_format.dart';
import 'package:finance_planner/features/planner/data/plan_repository.dart';
import 'package:finance_planner/features/planner/presentation/plan_outlook.dart';
import 'package:finance_planner/features/planner/presentation/plan_sheets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

class PlannerScreen extends ConsumerWidget {
  const PlannerScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final month = ref.watch(planMonthProvider);
    final mode = ref.watch(plannerModeProvider);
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
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: SizedBox(
              width: double.infinity,
              child: SegmentedButton<PlannerMode>(
                segments: const [
                  ButtonSegment(
                    value: PlannerMode.month,
                    label: Text('Month'),
                    icon: Icon(Icons.calendar_view_month_outlined),
                  ),
                  ButtonSegment(
                    value: PlannerMode.outlook,
                    label: Text('Outlook'),
                    icon: Icon(Icons.table_chart_outlined),
                  ),
                ],
                selected: {mode},
                showSelectedIcon: false,
                onSelectionChanged: (s) =>
                    ref.read(plannerModeProvider.notifier).show(s.first),
              ),
            ),
          ),
          if (mode == PlannerMode.outlook)
            const PlanOutlookSection()
          else ...[
            MonthSwitcher(
              month: month,
              onPrevious: ref.read(planMonthProvider.notifier).previous,
              onNext: ref.read(planMonthProvider.notifier).next,
            ),
            ..._monthBody(context, ref, view, data),
          ],
        ],
      ),
    );
  }

  List<Widget> _monthBody(
    BuildContext context,
    WidgetRef ref,
    AsyncValue<PlanMonthView> view,
    PlanMonthView? data,
  ) {
    return [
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
    ];
  }

  List<Widget> _sections(BuildContext context, WidgetRef ref, PlanMonthView v) {
    final carried = v.figures.carriedFrom;
    final empty =
        carried != null ||
        (v.figures.salaryMinor == 0 &&
            v.figures.extraIncomeMinor == 0 &&
            v.figures.savingsTargetMinor == 0 &&
            v.figures.investmentTargetMinor == 0 &&
            v.figures.items.isEmpty);
    return [
      PlanSummaryCard(view: v),
      const SizedBox(height: 16),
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
                    from: carried ?? DateTime(v.month.year, v.month.month - 1),
                    to: v.month,
                  );
              if (!context.mounted) return;
              final text = failureText(result);
              if (text != null) {
                showMessage(context, text, kind: MessageKind.error);
              }
            },
          ),
        ),
      _FiguresCard(view: v),
      _CommitmentsCard(view: v),
      _ItemsCard(view: v),
      const SizedBox(height: 16),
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
    final onHero = Theme.of(context).colorScheme.onPrimary;
    final soft = onHero.withValues(alpha: 0.78);
    Widget row(String label, int minor) => Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Flexible(
            child: Text(label, style: text.bodyMedium?.copyWith(color: soft)),
          ),
          MoneyText(
            _money(view, minor),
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
            s.isOverPlanned ? 'Over planned by' : 'Left to spend',
            style: text.bodyMedium?.copyWith(color: soft),
          ),
          const SizedBox(height: 2),
          MoneyText(
            _money(view, s.leftMinor.abs()),
            style: text.headlineMedium?.copyWith(
              color: onHero,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 12),
          row('Income', s.incomeMinor),
          row('Commitments still to pay', s.commitmentsMinor),
          row('Planned expenses', s.plannedMinor),
          row('Savings and investments', s.targetsMinor),
          if (s.excludedCommitments > 0)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(
                '${s.excludedCommitments} commitment(s) in another currency '
                'are not counted.',
                style: text.bodySmall?.copyWith(color: soft),
              ),
            ),
        ],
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
    final scheme = Theme.of(context).colorScheme;
    return SectionCard(
      icon: Icons.tune,
      color: const Color(0xFF3B82F6),
      title: 'Income and targets',
      trailing: Icon(Icons.edit_outlined, size: 18, color: scheme.outline),
      onTap: () => showFiguresSheet(context, view),
      child: Column(
        children: [
          if (f.carriedFrom case final from?)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text(
                'Carried over from ${formatMonthYear(from)}. '
                'Tap to make it this month\'s own.',
                style: Theme.of(
                  context,
                ).textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ),
          _row(
            context,
            f.salaryFromIncome ? 'Salary (recurring)' : 'Salary',
            MoneyText(_money(view, f.salaryMinor)),
          ),
          _row(
            context,
            f.extraFromIncome ? 'Extra income (recurring)' : 'Extra income',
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
    );
  }
}

class _CommitmentsCard extends StatelessWidget {
  const _CommitmentsCard({required this.view});

  final PlanMonthView view;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionHeader(title: 'Commitments due'),
        if (view.commitments.isEmpty)
          SizedBox(
            width: double.infinity,
            child: AppCard(
              child: Text(
                'Nothing left to pay this month.',
                style: text.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
          )
        else
          MenuGroup(
            dividerIndent: RowTile.dividerIndent,
            children: [
              for (final c in view.commitments)
                RowTile(
                  leading: const IconTile(
                    icon: Icons.event_outlined,
                    color: Color(0xFFF59E0B),
                    size: 40,
                  ),
                  title: c.name,
                  subtitle: c.inDefaultCurrency
                      ? formatShortDate(c.dueDate)
                      : '${formatShortDate(c.dueDate)} · other currency, '
                            'not counted',
                  trailing: c.inDefaultCurrency
                      ? MoneyText(
                          _money(view, c.outstandingMinor),
                          style: text.titleMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        )
                      : null,
                  onTap: () =>
                      context.push(AppRoutes.commitment(c.commitmentId)),
                ),
            ],
          ),
      ],
    );
  }
}

class _ItemsCard extends StatelessWidget {
  const _ItemsCard({required this.view});

  final PlanMonthView view;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionHeader(title: 'Planned expenses'),
        if (view.figures.items.isEmpty)
          SizedBox(
            width: double.infinity,
            child: AppCard(
              child: Text(
                'Add what you expect to spend besides commitments, such as '
                'groceries or fuel.',
                style: text.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
          )
        else
          MenuGroup(
            dividerIndent: RowTile.dividerIndent,
            children: [
              for (final item in view.figures.items)
                RowTile(
                  leading: IconTile(
                    icon: Icons.shopping_basket_outlined,
                    color: scheme.primary,
                    size: 40,
                  ),
                  title: item.name,
                  trailing: MoneyText(
                    _money(view, item.amountMinor),
                    style: text.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  onTap: () => showItemSheet(context, view, item: item),
                ),
            ],
          ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () => showItemSheet(context, view),
            icon: const Icon(Icons.add),
            label: const Text('Add planned expense'),
          ),
        ),
      ],
    );
  }
}

class PlanVsActualCard extends StatelessWidget {
  const PlanVsActualCard({required this.view, super.key});

  final PlanMonthView view;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final s = view.summary;
    final plannedSpending =
        s.commitmentsMinor + view.paidCommitmentsMinor + s.plannedMinor;
    final spendVar = view.comparison.spendingVarianceMinor;
    final incomeVar = view.comparison.incomeVarianceMinor;
    return SectionCard(
      icon: Icons.compare_arrows,
      color: const Color(0xFFA855F7),
      title: 'Plan against what happened',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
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
            style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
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
            style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
          ),
        ],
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
