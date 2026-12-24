import 'package:finance_planner/app/router/app_router.dart';
import 'package:finance_planner/core/dates/local_date.dart';
import 'package:finance_planner/core/money/money.dart';
import 'package:finance_planner/core/theme/app_style.dart';
import 'package:finance_planner/core/widgets/app_card.dart';
import 'package:finance_planner/core/widgets/list_widgets.dart';
import 'package:finance_planner/core/widgets/menu_group.dart';
import 'package:finance_planner/core/widgets/money_text.dart';
import 'package:finance_planner/core/widgets/month_switcher.dart';
import 'package:finance_planner/features/documents/data/document_exporter.dart';
import 'package:finance_planner/features/reports/data/report_exporter.dart';
import 'package:finance_planner/features/reports/data/report_repository.dart';
import 'package:finance_planner/features/reports/domain/drill_down.dart';
import 'package:finance_planner/features/reports/domain/report_calculator.dart';
import 'package:finance_planner/features/reports/domain/report_format.dart';
import 'package:finance_planner/features/reports/domain/report_models.dart';
import 'package:finance_planner/features/reports/presentation/report_charts.dart';
import 'package:finance_planner/features/transactions/data/transaction_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

class ReportsScreen extends ConsumerWidget {
  const ReportsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final month = ref.watch(reportMonthProvider);
    final spending = ref.watch(reportSpendingProvider);
    final trend = ref.watch(reportTrendProvider);
    final comparison = ref.watch(reportComparisonProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Reports')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          MonthSwitcher(
            month: month,
            onPrevious: ref.read(reportMonthProvider.notifier).previous,
            onNext: ref.read(reportMonthProvider.notifier).next,
          ),
          _Loaded<TrendReport>(
            value: trend,
            builder: (report) => _TotalsCard(report),
          ),
          const SizedBox(height: 16),
          _Loaded<SpendingReport>(
            value: spending,
            builder: (report) => _SpendingCard(
              report,
              onSlice: (slice) {
                final filter = drillDownFilter(slice, report);
                if (filter == null) return;
                ref.read(transactionFilterProvider.notifier).set(filter);
                context.go(AppRoutes.transactions);
              },
            ),
          ),
          const SizedBox(height: 16),
          _Loaded<TrendReport>(
            value: trend,
            builder: (report) => _TrendCard(report),
          ),
          const SizedBox(height: 16),
          _Loaded<ComparisonReport>(
            value: comparison,
            builder: (report) => _ComparisonCard(report),
          ),
          _ExportCard(month: month),
        ],
      ),
    );
  }
}

/// Shows a loader, an error line, or the loaded report.
class _Loaded<T> extends StatelessWidget {
  const _Loaded({required this.value, required this.builder});

  final AsyncValue<T> value;
  final Widget Function(T) builder;

  @override
  Widget build(BuildContext context) {
    final data = value.asData?.value;
    if (data != null) return builder(data);
    if (value.hasError) {
      return const Padding(
        padding: EdgeInsets.all(16),
        child: Text('This report could not be loaded.'),
      );
    }
    return const Padding(
      padding: EdgeInsets.all(32),
      child: Center(child: CircularProgressIndicator()),
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.text, this.icon, this.color);

  final String text;
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: Row(
      children: [
        IconTile(icon: icon, color: color, size: 36),
        const SizedBox(width: 12),
        Expanded(
          child: Text(text, style: Theme.of(context).textTheme.titleMedium),
        ),
      ],
    ),
  );
}

class _Dot extends StatelessWidget {
  const _Dot(this.color);

  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    width: 12,
    height: 12,
    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
  );
}

class _TotalsCard extends StatelessWidget {
  const _TotalsCard(this.report);

  final TrendReport report;

  @override
  Widget build(BuildContext context) {
    final totals = report.points.last;
    final finance = context.financeColors;
    Widget column(String label, int minor, MoneyTone tone, Color color) =>
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              ),
              const SizedBox(height: 8),
              Text(label, style: Theme.of(context).textTheme.labelMedium),
              const SizedBox(height: 4),
              MoneyText(
                Money(minor, currencyCode: report.currencyCode),
                tone: tone,
                style: Theme.of(
                  context,
                ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
              ),
            ],
          ),
        );
    return AppCard(
      child: Row(
        children: [
          column(
            'Income',
            totals.incomeMinor,
            MoneyTone.income,
            finance.income,
          ),
          column(
            'Spending',
            totals.expenseMinor,
            MoneyTone.expense,
            finance.expense,
          ),
          column(
            'Net',
            totals.netMinor,
            MoneyTone.neutral,
            Theme.of(context).colorScheme.primary,
          ),
        ],
      ),
    );
  }
}

class _SpendingCard extends StatelessWidget {
  const _SpendingCard(this.report, {required this.onSlice});

  final SpendingReport report;

  /// Called when a legend row is tapped; the "Other" row is not tappable.
  final void Function(SpendSlice slice) onSlice;

  @override
  Widget build(BuildContext context) {
    final colors = sliceColors(context, report.slices, report.labels);
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _Heading(
            'Spending by category',
            Icons.donut_large_outlined,
            Color(0xFFF59E0B),
          ),
          if (report.slices.isEmpty)
            const Text('No spending recorded this month.')
          else ...[
            SpendingDonut(slices: report.slices, colors: colors),
            const SizedBox(height: 12),
            for (var i = 0; i < report.slices.length; i++)
              InkWell(
                onTap: report.slices[i].kind == SliceKind.other
                    ? null
                    : () => onSlice(report.slices[i]),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Row(
                    children: [
                      _Dot(colors[i]),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          sliceLabel(report.slices[i], report.labels),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      MoneyText(
                        Money(
                          report.slices[i].totalMinor,
                          currencyCode: report.currencyCode,
                        ),
                      ),
                      SizedBox(
                        width: 64,
                        child: Text(
                          formatShare(report.slices[i].shareBasisPoints),
                          textAlign: TextAlign.end,
                        ),
                      ),
                      SizedBox(
                        width: 20,
                        child: report.slices[i].kind == SliceKind.other
                            ? null
                            : const Icon(Icons.chevron_right, size: 18),
                      ),
                    ],
                  ),
                ),
              ),
            const SizedBox(height: 4),
            Text(
              'Tap a category to see its transactions.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ],
      ),
    );
  }
}

class _TrendCard extends StatelessWidget {
  const _TrendCard(this.report);

  final TrendReport report;

  @override
  Widget build(BuildContext context) {
    final finance = context.financeColors;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _Heading(
            'Last ${report.points.length} months',
            Icons.bar_chart_outlined,
            const Color(0xFF3B82F6),
          ),
          TrendBars(points: report.points),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _Dot(finance.income),
              const SizedBox(width: 6),
              const Text('Income'),
              const SizedBox(width: 20),
              _Dot(finance.expense),
              const SizedBox(width: 6),
              const Text('Spending'),
            ],
          ),
          const SizedBox(height: 8),
          for (final point in report.points.reversed)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  SizedBox(
                    width: 48,
                    child: Text(shortMonthNames[point.month.month - 1]),
                  ),
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: MoneyText(
                        Money(
                          point.incomeMinor,
                          currencyCode: report.currencyCode,
                        ),
                        tone: MoneyTone.income,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: MoneyText(
                        Money(
                          point.expenseMinor,
                          currencyCode: report.currencyCode,
                        ),
                        tone: MoneyTone.expense,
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

String _changeText(CategoryChange change, String Function(int) amount) {
  if (change.changeMinor == 0) return 'No change';
  final direction = change.changeMinor > 0 ? 'Up' : 'Down';
  final percent = change.changeBasisPoints;
  return '$direction ${amount(change.changeMinor.abs())}'
      '${percent == null ? '' : ' (${formatChange(percent)})'}';
}

class _ComparisonCard extends StatelessWidget {
  const _ComparisonCard(this.report);

  final ComparisonReport report;

  @override
  Widget build(BuildContext context) {
    final finance = context.financeColors;
    final previous = formatMonthYear(report.previousMonth);
    String amount(int minor) => formatReportAmount(minor, report.currencyCode);
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _Heading(
            'Compared with $previous',
            Icons.compare_arrows,
            const Color(0xFFA855F7),
          ),
          if (report.changes.isEmpty)
            const Text('No spending in either month.')
          else ...[
            Text(
              'Total ${amount(report.currentTotalMinor)}, '
              'was ${amount(report.previousTotalMinor)}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            for (final change in report.changes)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            change.categoryId == null
                                ? 'Uncategorised'
                                : report.labels[change.categoryId]?.name ??
                                      'Unknown',
                            overflow: TextOverflow.ellipsis,
                          ),
                          Text(
                            '${amount(change.currentMinor)}, '
                            'was ${amount(change.previousMinor)}',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        _changeText(change, amount),
                        textAlign: TextAlign.end,
                        style: TextStyle(
                          // More spending is the unwelcome direction.
                          color: change.changeMinor > 0
                              ? finance.expense
                              : change.changeMinor < 0
                              ? finance.income
                              : null,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }
}

/// Makes a CSV or PDF for the shown month (or year) and opens the share
/// sheet. Nothing is uploaded; the temporary file is removed afterwards.
class _ExportCard extends ConsumerStatefulWidget {
  const _ExportCard({required this.month});

  final DateTime month;

  @override
  ConsumerState<_ExportCard> createState() => _ExportCardState();
}

class _ExportCardState extends ConsumerState<_ExportCard> {
  bool _busy = false;

  Future<void> _run(
    Future<ExportedFile> Function(ReportExporter) make, {
    required String subject,
    bool emptyMeansNothing = false,
  }) async {
    if (_busy) return;
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    final exporter = ref.read(reportExporterProvider);
    final sharer = ref.read(fileSharerProvider);
    ExportedFile? made;
    try {
      made = await make(exporter);
      if (emptyMeansNothing && made.rowCount == 0) {
        messenger.showSnackBar(
          const SnackBar(
            content: Text('There are no transactions in that period.'),
          ),
        );
      } else {
        await sharer.shareFiles([made.file], subject: subject);
      }
    } on Object {
      messenger.showSnackBar(
        const SnackBar(content: Text('The file could not be created.')),
      );
    } finally {
      if (made != null) await exporter.cleanUp([made.file]);
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final month = widget.month;
    final name = formatMonthYear(month);
    final scheme = Theme.of(context).colorScheme;
    Widget row(IconData icon, Color color, String title, VoidCallback run) =>
        RowTile(
          leading: IconTile(icon: icon, color: color, size: 40),
          title: title,
          trailing: Icon(Icons.chevron_right, color: scheme.onSurfaceVariant),
          onTap: _busy ? null : run,
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionHeader(title: 'Export'),
        MenuGroup(
          dividerIndent: RowTile.dividerIndent,
          children: [
            row(
              Icons.picture_as_pdf_outlined,
              const Color(0xFFEF4444),
              'Summary for $name (PDF)',
              () => _run(
                (exporter) => exporter.exportSummaryPdf(month),
                subject: 'Summary $name',
              ),
            ),
            row(
              Icons.table_chart_outlined,
              const Color(0xFF22C55E),
              'Transactions for $name (CSV)',
              () => _run(
                (exporter) => exporter.exportTransactionsCsv(
                  from: firstOfMonth(month),
                  toExclusive: firstOfNextMonth(month),
                ),
                subject: 'Transactions $name',
                emptyMeansNothing: true,
              ),
            ),
            row(
              Icons.table_chart_outlined,
              const Color(0xFF14B8A6),
              'Transactions for ${month.year} (CSV)',
              () => _run(
                (exporter) => exporter.exportTransactionsCsv(
                  from: DateTime(month.year),
                  toExclusive: DateTime(month.year + 1),
                ),
                subject: 'Transactions ${month.year}',
                emptyMeansNothing: true,
              ),
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
          child: Text(
            'Opens the share sheet. Nothing is uploaded.',
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
          ),
        ),
      ],
    );
  }
}
