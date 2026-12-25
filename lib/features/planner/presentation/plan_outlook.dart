import 'package:finance_planner/core/money/money.dart';
import 'package:finance_planner/core/money/money_formatter.dart';
import 'package:finance_planner/core/theme/app_style.dart';
import 'package:finance_planner/core/widgets/app_card.dart';
import 'package:finance_planner/core/widgets/list_widgets.dart';
import 'package:finance_planner/core/widgets/money_text.dart';
import 'package:finance_planner/features/planner/data/plan_repository.dart';
import 'package:finance_planner/features/planner/domain/plan_calculator.dart';
import 'package:finance_planner/features/reports/presentation/report_charts.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// The next few months side by side: a table of the plan figures, a total
/// line, and a chart of what is left each month. Tapping a month opens it in
/// the Planner.
class PlanOutlookSection extends ConsumerWidget {
  const PlanOutlookSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final months = ref.watch(outlookMonthsProvider);
    final outlook = ref.watch(planOutlookProvider);
    final data = outlook.asData?.value;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: double.infinity,
          child: SegmentedButton<int>(
            segments: const [
              ButtonSegment(value: 3, label: Text('3 months')),
              ButtonSegment(value: 6, label: Text('6 months')),
              ButtonSegment(value: 12, label: Text('12 months')),
            ],
            selected: {months},
            showSelectedIcon: false,
            onSelectionChanged: (s) =>
                ref.read(outlookMonthsProvider.notifier).set(s.first),
          ),
        ),
        const SizedBox(height: 16),
        if (outlook.hasError)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Text('The outlook could not be loaded.'),
          )
        else if (data == null)
          const Padding(
            padding: EdgeInsets.all(48),
            child: Center(child: CircularProgressIndicator()),
          )
        else ...[
          PlanOutlookTable(
            outlook: data,
            onOpen: (month) {
              ref.read(planMonthProvider.notifier).jumpTo(month);
              ref.read(plannerModeProvider.notifier).show(PlannerMode.month);
            },
          ),
          const SectionHeader(title: 'Left to spend each month'),
          AppCard(child: PlanOutlookChart(outlook: data)),
          const SizedBox(height: 12),
          _OutlookNotes(outlook: data),
        ],
      ],
    );
  }
}

const double _monthWidth = 84;
const double _columnWidth = 96;
const MoneyFormatter _plain = MoneyFormatter(
  symbolStyle: CurrencySymbolStyle.none,
);

class PlanOutlookTable extends StatelessWidget {
  const PlanOutlookTable({
    required this.outlook,
    required this.onOpen,
    super.key,
  });

  final PlanOutlook outlook;
  final ValueChanged<DateTime> onOpen;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final head = text.labelMedium?.copyWith(
      color: scheme.onSurfaceVariant,
      fontWeight: FontWeight.w600,
    );

    Widget cell(Widget child, {double width = _columnWidth}) => SizedBox(
      width: width,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
        child: Align(alignment: Alignment.centerRight, child: child),
      ),
    );

    Widget money(int minor, {bool left = false, bool bold = false}) {
      final base = text.bodyMedium?.copyWith(
        fontWeight: bold || left ? FontWeight.w700 : FontWeight.w400,
        color: left && minor < 0 ? scheme.error : null,
      );
      return MoneyText(
        Money(minor, currencyCode: outlook.currencyCode),
        formatter: _plain,
        style: base,
      );
    }

    Widget line(
      Widget label,
      PlanSummary s, {
      bool bold = false,
      VoidCallback? onTap,
    }) => InkWell(
      onTap: onTap,
      child: Row(
        children: [
          SizedBox(
            width: _monthWidth,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: label,
            ),
          ),
          cell(money(s.incomeMinor, bold: bold)),
          cell(money(s.commitmentsMinor, bold: bold)),
          cell(money(s.plannedMinor, bold: bold)),
          cell(money(s.targetsMinor, bold: bold)),
          cell(money(s.leftMinor, left: true)),
        ],
      ),
    );

    final divider = Divider(height: 1, color: scheme.outlineVariant);
    final total = totalOutlook(outlook.rows);
    return AppCard(
      padding: EdgeInsets.zero,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Column(
          children: [
            Row(
              children: [
                SizedBox(
                  width: _monthWidth,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 12, 6, 6),
                    child: Text('Month', style: head),
                  ),
                ),
                for (final label in const [
                  'Income',
                  'Commitments',
                  'Planned',
                  'Targets',
                  'Left',
                ])
                  SizedBox(
                    width: _columnWidth,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(6, 12, 6, 6),
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: Text(label, style: head),
                      ),
                    ),
                  ),
              ],
            ),
            for (final row in outlook.rows) ...[
              divider,
              line(
                Text(
                  '${shortMonthNames[row.month.month - 1]} '
                  '${row.month.year % 100}',
                  style: text.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
                ),
                row.summary,
                onTap: () => onOpen(row.month),
              ),
            ],
            divider,
            line(
              Text(
                'Total',
                style: text.bodyMedium?.copyWith(fontWeight: FontWeight.w700),
              ),
              total,
              bold: true,
            ),
          ],
        ),
      ),
    );
  }
}

class PlanOutlookChart extends StatelessWidget {
  const PlanOutlookChart({required this.outlook, super.key});

  final PlanOutlook outlook;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final colors = context.financeColors;
    final rows = outlook.rows;
    final values = [for (final r in rows) r.summary.leftMinor.toDouble()];
    final high = values.fold<double>(0, (a, b) => b > a ? b : a);
    final low = values.fold<double>(0, (a, b) => b < a ? b : a);
    return Semantics(
      label: 'Chart of what is left to spend each month',
      child: SizedBox(
        height: 170,
        child: BarChart(
          BarChartData(
            alignment: BarChartAlignment.spaceAround,
            maxY: high == 0 ? 1 : high * 1.15,
            minY: low * 1.15,
            barTouchData: BarTouchData(enabled: false),
            gridData: const FlGridData(show: false),
            borderData: FlBorderData(show: false),
            titlesData: FlTitlesData(
              leftTitles: const AxisTitles(),
              rightTitles: const AxisTitles(),
              topTitles: const AxisTitles(),
              bottomTitles: AxisTitles(
                sideTitles: SideTitles(
                  showTitles: true,
                  reservedSize: 26,
                  getTitlesWidget: (value, meta) {
                    final index = value.toInt();
                    if (index < 0 || index >= rows.length) {
                      return const SizedBox.shrink();
                    }
                    return Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        shortMonthNames[rows[index].month.month - 1],
                        style: Theme.of(context).textTheme.labelSmall,
                      ),
                    );
                  },
                ),
              ),
            ),
            barGroups: [
              for (var i = 0; i < rows.length; i++)
                BarChartGroupData(
                  x: i,
                  barRods: [
                    BarChartRodData(
                      toY: values[i],
                      color: values[i] < 0 ? scheme.error : colors.income,
                      width: rows.length > 6 ? 12 : 18,
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _OutlookNotes extends StatelessWidget {
  const _OutlookNotes({required this.outlook});

  final PlanOutlook outlook;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodySmall?.copyWith(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    );
    final excluded = totalOutlook(outlook.rows).excludedCommitments;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Amounts in ${outlook.currencyCode}. Income comes from recurring '
            'income, or the carried-over figures. Commitments are the unpaid '
            'due dates. Tap a month to open it.',
            style: style,
          ),
          if (excluded > 0) ...[
            const SizedBox(height: 4),
            Text(
              '$excluded commitment(s) in another currency are not counted.',
              style: style,
            ),
          ],
        ],
      ),
    );
  }
}
