import 'dart:async';

import 'package:finance_planner/app/router/app_router.dart';
import 'package:finance_planner/core/dates/local_date.dart';
import 'package:finance_planner/core/money/money.dart';
import 'package:finance_planner/core/widgets/feedback.dart';
import 'package:finance_planner/core/widgets/list_widgets.dart';
import 'package:finance_planner/core/widgets/menu_group.dart';
import 'package:finance_planner/core/widgets/money_text.dart';
import 'package:finance_planner/core/widgets/selection.dart';
import 'package:finance_planner/features/commitments/presentation/commitment_format.dart';
import 'package:finance_planner/features/documents/data/document_exporter.dart';
import 'package:finance_planner/features/income/data/income_repository.dart';
import 'package:finance_planner/features/income/domain/income_models.dart';
import 'package:finance_planner/features/reports/data/report_exporter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// More > Recurring income: salary, rent and other money you expect on a
/// schedule.
class IncomeScreen extends ConsumerStatefulWidget {
  const IncomeScreen({super.key});

  @override
  ConsumerState<IncomeScreen> createState() => _IncomeScreenState();
}

class _IncomeScreenState extends ConsumerState<IncomeScreen> {
  final Set<String> _selected = {};

  bool get _selecting => _selected.isNotEmpty;

  List<IncomeItem> get _all =>
      ref.read(incomeListProvider).asData?.value ?? const <IncomeItem>[];

  List<IncomeItem> get _chosen => [
    for (final i in _all)
      if (_selected.contains(i.id)) i,
  ];

  void _toggle(String id) => setState(() {
    if (!_selected.remove(id)) _selected.add(id);
  });

  void _start(String id) => setState(() => _selected.add(id));

  void _clearSelection() => setState(_selected.clear);

  void _toggleAll() {
    final ids = [for (final i in _all) i.id];
    setState(() {
      if (ids.every(_selected.contains)) {
        _selected.clear();
      } else {
        _selected.addAll(ids);
      }
    });
  }

  void _report({
    required List<String> done,
    required int total,
    required String? problem,
    required String doneText,
    required Future<Object?> Function() undo,
  }) {
    if (done.isEmpty) {
      showMessage(
        context,
        problem ?? 'Nothing was changed.',
        kind: MessageKind.error,
      );
      return;
    }
    final failed = total - done.length;
    showMessage(
      context,
      failed == 0
          ? doneText
          : '$doneText. $failed could not be changed: $problem',
      kind: failed == 0 ? MessageKind.info : MessageKind.error,
      actionLabel: 'Undo',
      onAction: undo,
    );
  }

  Future<void> _deleteSelected() async {
    final ids = _selected.toList();
    final confirmed = await confirmAction(
      context,
      title: ids.length == 1
          ? 'Delete 1 recurring income?'
          : 'Delete ${ids.length} recurring incomes?',
      message:
          'Income already recorded stays in your transactions. You can undo '
          'this right after.',
      confirmLabel: 'Delete',
    );
    if (!confirmed || !mounted) return;
    final repository = ref.read(incomeRepositoryProvider);
    final done = <String>[];
    String? problem;
    for (final id in ids) {
      final result = await repository.softDelete(id);
      result.when(ok: (_) => done.add(id), err: (f) => problem ??= f.message);
    }
    if (!mounted) return;
    _clearSelection();
    _report(
      done: done,
      total: ids.length,
      problem: problem,
      doneText: done.length == 1
          ? 'Recurring income deleted'
          : '${done.length} recurring incomes deleted',
      undo: () => Future.wait([for (final id in done) repository.restore(id)]),
    );
  }

  Future<void> _setActive({required bool active}) async {
    final repository = ref.read(incomeRepositoryProvider);
    final targets = [
      for (final i in _chosen)
        if (i.isActive != active) i.id,
    ];
    final done = <String>[];
    String? problem;
    for (final id in targets) {
      final result = await repository.setActive(id, active: active);
      result.when(ok: (_) => done.add(id), err: (f) => problem ??= f.message);
    }
    if (!mounted) return;
    _clearSelection();
    _report(
      done: done,
      total: targets.length,
      problem: problem,
      doneText: active
          ? (done.length == 1
                ? 'Recurring income resumed'
                : '${done.length} recurring incomes resumed')
          : (done.length == 1
                ? 'Recurring income paused'
                : '${done.length} recurring incomes paused'),
      undo: () async {
        for (final id in done) {
          await repository.setActive(id, active: !active);
        }
        return null;
      },
    );
  }

  Future<void> _exportSelected() async {
    final say = MessageSender.of(context);
    final exporter = ref.read(reportExporterProvider);
    final sharer = ref.read(fileSharerProvider);
    ExportedFile? made;
    try {
      made = await exporter.exportIncomesCsv(_chosen);
      await sharer.shareFiles([
        made.file,
      ], subject: 'Finance Planner recurring income');
    } on Object {
      say.show('The file could not be created.', kind: MessageKind.error);
    } finally {
      if (made != null) await exporter.cleanUp([made.file]);
    }
  }

  @override
  Widget build(BuildContext context) {
    final incomes = ref.watch(incomeListProvider);
    final allIds = [
      for (final i in incomes.asData?.value ?? const <IncomeItem>[]) i.id,
    ];
    final chosen = _chosen;
    return PopScope(
      canPop: !_selecting,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _clearSelection();
      },
      child: Scaffold(
        appBar: _selecting
            ? selectionAppBar(
                count: _selected.length,
                allSelected:
                    allIds.isNotEmpty && allIds.every(_selected.contains),
                onClose: _clearSelection,
                onToggleAll: _toggleAll,
                actions: [
                  IconButton(
                    tooltip: 'Delete',
                    icon: const Icon(Icons.delete_outline),
                    onPressed: _deleteSelected,
                  ),
                  PopupMenuButton<String>(
                    tooltip: 'More',
                    onSelected: (value) {
                      switch (value) {
                        case 'pause':
                          unawaited(_setActive(active: false));
                        case 'resume':
                          unawaited(_setActive(active: true));
                        case 'csv':
                          unawaited(_exportSelected());
                      }
                    },
                    itemBuilder: (_) => [
                      if (chosen.any((i) => i.isActive))
                        const PopupMenuItem(
                          value: 'pause',
                          child: Text('Pause'),
                        ),
                      if (chosen.any((i) => !i.isActive))
                        const PopupMenuItem(
                          value: 'resume',
                          child: Text('Resume'),
                        ),
                      const PopupMenuItem(
                        value: 'csv',
                        child: Text('Export to CSV'),
                      ),
                    ],
                  ),
                ],
              )
            : AppBar(title: const Text('Recurring income')),
        floatingActionButton: _selecting
            ? null
            : FloatingActionButton.extended(
                onPressed: () => context.push(AppRoutes.addIncome),
                icon: const Icon(Icons.add),
                label: const Text('Add income'),
              ),
        body: incomes.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (error, stack) => const Center(
            child: Text('Recurring income could not be loaded.'),
          ),
          data: (items) {
            if (items.isEmpty) {
              return const EmptyState(
                icon: Icons.savings_outlined,
                title: 'No recurring income yet',
                message:
                    'Add your salary or rent once. Each month it shows up as '
                    'expected income, and one tap records it when it arrives.',
              );
            }
            final active = [
              for (final item in items)
                if (item.isActive) item,
            ];
            final paused = [
              for (final item in items)
                if (!item.isActive) item,
            ];
            return ListView(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 96),
              children: [
                if (active.isNotEmpty) ...[
                  const SectionHeader(
                    title: 'Active',
                    padding: EdgeInsets.fromLTRB(4, 16, 4, 8),
                  ),
                  _group(active),
                ],
                if (paused.isNotEmpty) ...[
                  const SectionHeader(title: 'Paused'),
                  _group(paused),
                ],
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _group(List<IncomeItem> items) => MenuGroup(
    dividerIndent: RowTile.dividerIndent,
    children: [
      for (final item in items)
        SelectionRow(
          key: ValueKey('select-${item.id}'),
          selected: _selected.contains(item.id),
          selecting: _selecting,
          onLongPress: () => _selecting ? _toggle(item.id) : _start(item.id),
          child: _IncomeTile(
            item: item,
            onTap: _selecting ? () => _toggle(item.id) : null,
          ),
        ),
    ],
  );
}

class _IncomeTile extends StatelessWidget {
  const _IncomeTile({required this.item, this.onTap});

  final IncomeItem item;

  /// Replaces opening the income (while rows are being selected).
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final next = item.nextDue;
    final rule = describeRule(item.rule, item.frequency);
    return RowTile(
      leading: IconTile(
        icon: item.isSalary ? Icons.work_outline : Icons.savings_outlined,
        color: const Color(0xFF22C55E),
        size: 40,
      ),
      title: item.name,
      subtitle: next == null ? rule : '$rule · next ${formatShortDate(next)}',
      trailing: MoneyText(
        Money(item.expectedAmountMinor, currencyCode: item.currencyCode),
        style: Theme.of(
          context,
        ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
      ),
      onTap: onTap ?? () => context.push(AppRoutes.income(item.id)),
    );
  }
}
