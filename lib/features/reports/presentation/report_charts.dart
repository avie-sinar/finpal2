import 'package:finance_planner/core/theme/app_style.dart';
import 'package:finance_planner/features/reports/domain/report_calculator.dart';
import 'package:finance_planner/features/reports/domain/report_models.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:material_ui/material_ui.dart';

const List<String> shortMonthNames = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec', //
];

/// What a slice is called on screen.
String sliceLabel(SpendSlice slice, Map<String, ReportCategoryLabel> labels) =>
    switch (slice.kind) {
      SliceKind.other => 'Other',
      SliceKind.uncategorised => 'Uncategorised',
      SliceKind.category => labels[slice.categoryId]?.name ?? 'Unknown',
    };

/// A colour for each slice: the category's own colour when it has one,
/// otherwise a theme colour, so two slices rarely look alike.
List<Color> sliceColors(
  BuildContext context,
  List<SpendSlice> slices,
  Map<String, ReportCategoryLabel> labels,
) {
  final scheme = Theme.of(context).colorScheme;
  final fallback = [
    scheme.primary,
    scheme.tertiary,
    scheme.secondary,
    scheme.error,
    scheme.inversePrimary,
    scheme.outline,
  ];
  return [
    for (var i = 0; i < slices.length; i++)
      switch (slices[i].kind) {
        SliceKind.other => scheme.outline,
        SliceKind.uncategorised => scheme.outlineVariant,
        SliceKind.category =>
          labels[slices[i].categoryId]?.colorValue != null
              ? Color(labels[slices[i].categoryId]!.colorValue!)
              : fallback[i % fallback.length],
      },
  ];
}

/// A ring showing how spending splits across categories. The legend next to
/// it carries the same information in words and numbers.
class SpendingDonut extends StatelessWidget {
  const SpendingDonut({required this.slices, required this.colors, super.key});

  final List<SpendSlice> slices;
  final List<Color> colors;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Chart of spending by category',
      child: SizedBox(
        height: 180,
        child: PieChart(
          PieChartData(
            sectionsSpace: 2,
            centerSpaceRadius: 48,
            pieTouchData: PieTouchData(enabled: false),
            sections: [
              for (var i = 0; i < slices.length; i++)
                PieChartSectionData(
                  value: slices[i].totalMinor.toDouble(),
                  color: colors[i],
                  showTitle: false,
                  radius: 28,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Income and spending side by side for each month. Only drawn for shape:
/// the exact amounts are listed under the chart.
class TrendBars extends StatelessWidget {
  const TrendBars({required this.points, super.key});

  final List<MonthTotals> points;

  @override
  Widget build(BuildContext context) {
    final colors = context.financeColors;
    var top = 1;
    for (final point in points) {
      if (point.incomeMinor > top) top = point.incomeMinor;
      if (point.expenseMinor > top) top = point.expenseMinor;
    }
    return Semantics(
      label: 'Chart of income and spending by month',
      child: SizedBox(
        height: 160,
        child: BarChart(
          BarChartData(
            alignment: BarChartAlignment.spaceAround,
            maxY: top * 1.1,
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
                    if (index < 0 || index >= points.length) {
                      return const SizedBox.shrink();
                    }
                    return Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        shortMonthNames[points[index].month.month - 1],
                        style: Theme.of(context).textTheme.labelSmall,
                      ),
                    );
                  },
                ),
              ),
            ),
            barGroups: [
              for (var i = 0; i < points.length; i++)
                BarChartGroupData(
                  x: i,
                  barsSpace: 3,
                  barRods: [
                    BarChartRodData(
                      toY: points[i].incomeMinor.toDouble(),
                      color: colors.income,
                      width: 9,
                      borderRadius: BorderRadius.circular(2),
                    ),
                    BarChartRodData(
                      toY: points[i].expenseMinor.toDouble(),
                      color: colors.expense,
                      width: 9,
                      borderRadius: BorderRadius.circular(2),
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
