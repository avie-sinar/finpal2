import 'package:finance_planner/features/simulator/domain/simulator_models.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:material_ui/material_ui.dart';

String _compact(double value) {
  final abs = value.abs();
  final sign = value < 0 ? '-' : '';
  if (abs >= 1000000) return '$sign${(abs / 1000000).toStringAsFixed(1)}M';
  if (abs >= 1000) {
    return '$sign${(abs / 1000).toStringAsFixed(abs >= 10000 ? 0 : 1)}K';
  }
  return '$sign${abs.toStringAsFixed(0)}';
}

/// The balance month by month: the plain path against the one with changes.
class SimulatorChart extends StatelessWidget {
  const SimulatorChart({
    required this.result,
    required this.exponent,
    super.key,
  });

  final SimResult result;

  /// Decimal places of the currency, to turn minor units into whole ones.
  final int exponent;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    var divisor = 1.0;
    for (var i = 0; i < exponent; i++) {
      divisor *= 10;
    }
    List<FlSpot> spots(List<SimMonth> path) => [
      for (final m in path)
        FlSpot(m.month.toDouble(), m.balanceMinor / divisor),
    ];
    final step = result.months <= 6 ? 1 : (result.months <= 12 ? 2 : 4);
    return Semantics(
      label: 'Chart of the balance with and without your changes',
      child: SizedBox(
        height: 220,
        child: LineChart(
          LineChartData(
            gridData: FlGridData(
              drawVerticalLine: false,
              getDrawingHorizontalLine: (value) => FlLine(
                color: scheme.outlineVariant.withValues(alpha: 0.5),
                strokeWidth: 1,
              ),
            ),
            borderData: FlBorderData(show: false),
            titlesData: FlTitlesData(
              topTitles: const AxisTitles(),
              rightTitles: const AxisTitles(),
              leftTitles: AxisTitles(
                sideTitles: SideTitles(
                  showTitles: true,
                  reservedSize: 44,
                  getTitlesWidget: (value, meta) => Text(
                    _compact(value),
                    style: Theme.of(context).textTheme.labelSmall,
                  ),
                ),
              ),
              bottomTitles: AxisTitles(
                sideTitles: SideTitles(
                  showTitles: true,
                  reservedSize: 24,
                  interval: step.toDouble(),
                  getTitlesWidget: (value, meta) => Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      'M${value.toInt()}',
                      style: Theme.of(context).textTheme.labelSmall,
                    ),
                  ),
                ),
              ),
            ),
            lineBarsData: [
              LineChartBarData(
                spots: spots(result.plain),
                color: scheme.onSurfaceVariant,
                barWidth: 2,
                dotData: const FlDotData(show: false),
                dashArray: [6, 4],
              ),
              LineChartBarData(
                spots: spots(result.changed),
                color: scheme.primary,
                barWidth: 3,
                dotData: const FlDotData(show: false),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
