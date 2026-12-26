import 'dart:async';

import 'package:finance_planner/app/router/app_router.dart';
import 'package:finance_planner/core/dates/local_date.dart';
import 'package:finance_planner/core/money/money.dart';
import 'package:finance_planner/core/widgets/feedback.dart';
import 'package:finance_planner/core/widgets/list_widgets.dart';
import 'package:finance_planner/core/widgets/menu_group.dart';
import 'package:finance_planner/core/widgets/money_text.dart';
import 'package:finance_planner/core/widgets/selection.dart';
import 'package:finance_planner/features/commitments/data/commitment_providers.dart';
import 'package:finance_planner/features/commitments/data/commitment_repository.dart';
import 'package:finance_planner/features/commitments/domain/commitment_filter.dart';
import 'package:finance_planner/features/commitments/domain/commitment_models.dart';
import 'package:finance_planner/features/commitments/domain/schedule_status.dart';
import 'package:finance_planner/features/commitments/presentation/commitment_filter_sheet.dart';
import 'package:finance_planner/features/commitments/presentation/commitment_format.dart';
import 'package:finance_planner/features/documents/data/document_exporter.dart';
import 'package:finance_planner/features/reports/data/report_exporter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// The commitments tab: what is overdue, due today and coming up, with
/// search and filters.
class CommitmentsScreen extends ConsumerStatefulWidget {
  const CommitmentsScreen({super.key});

  @override
  ConsumerState<CommitmentsScreen> createState() => _CommitmentsScreenState();
}

class _CommitmentsScreenState extends ConsumerState<CommitmentsScreen> {
  final TextEditingController _search = TextEditingController();
  bool _searching = false;
  final Set<String> _selected = {};

  bool get _selecting => _selected.isNotEmpty;

  List<LedgerCommitment> get _everything =>
      ref.read(commitmentListProvider).asData?.value ??
      const <LedgerCommitment>[];

  List<LedgerCommitment> get _chosen => [
    for (final c in _everything)
      if (_selected.contains(c.id)) c,
  ];

  void _toggle(String id) => setState(() {
    if (!_selected.remove(id)) _selected.add(id);
  });

  void _start(String id) => setState(() => _selected.add(id));

  void _clearSelection() => setState(_selected.clear);

  void _toggleAll() {
    final shown = ref.read(filteredCommitmentsProvider).asData?.value;
    final ids = [for (final c in shown ?? const <LedgerCommitment>[]) c.id];
    setState(() {
      if (ids.every(_selected.contains)) {
        _selected.clear();
      } else {
        _selected.addAll(ids);
      }
    });
  }

  Future<void> _deleteSelected() async {
    final ids = _selected.toList();
    final confirmed = await confirmAction(
      context,
      title: ids.length == 1
          ? 'Delete 1 commitment?'
          : 'Delete ${ids.length} commitments?',
      message:
          'Their payments are kept as ordinary transactions. You can undo '
          'this right after.',
      confirmLabel: 'Delete',
    );
    if (!confirmed || !mounted) return;
    final repository = ref.read(commitmentRepositoryProvider);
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
          ? 'Commitment deleted'
          : '${done.length} commitments deleted',
      undo: () => Future.wait([for (final id in done) repository.restore(id)]),
    );
  }

  /// Pauses (or resumes) the selected commitments that are not already so.
  Future<void> _setActive({required bool active}) async {
    final repository = ref.read(commitmentRepositoryProvider);
    final targets = [
      for (final c in _chosen)
        if (c.isActive != active) c.id,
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
                ? 'Commitment resumed'
                : '${done.length} commitments resumed')
          : (done.length == 1
                ? 'Commitment paused'
                : '${done.length} commitments paused'),
      undo: () => _undoActive(repository, done, active: !active),
    );
  }

  Future<void> _undoActive(
    CommitmentRepository repository,
    List<String> ids, {
    required bool active,
  }) async {
    for (final id in ids) {
      await repository.setActive(id, active: active);
    }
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

  Future<void> _exportSelected() async {
    final say = MessageSender.of(context);
    final exporter = ref.read(reportExporterProvider);
    final sharer = ref.read(fileSharerProvider);
    ExportedFile? made;
    try {
      made = await exporter.exportCommitmentsCsv(_chosen);
      await sharer.shareFiles([
        made.file,
      ], subject: 'Finance Planner commitments');
    } on Object {
      say.show('The file could not be created.', kind: MessageKind.error);
    } finally {
      if (made != null) await exporter.cleanUp([made.file]);
    }
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _stopSearching() {
    _search.clear();
    ref.read(commitmentFilterProvider.notifier).setQuery('');
    setState(() => _searching = false);
  }

  @override
  Widget build(BuildContext context) {
    final all = ref.watch(commitmentListProvider);
    final shown = ref.watch(filteredCommitmentsProvider);
    final filter = ref.watch(commitmentFilterProvider);
    final today = dateOnly(DateTime.now());
    final hasAny = all.asData?.value.isNotEmpty ?? false;
    final shownIds = [
      for (final c in shown.asData?.value ?? const <LedgerCommitment>[]) c.id,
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
                    shownIds.isNotEmpty && shownIds.every(_selected.contains),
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
                      if (chosen.any((c) => c.isActive))
                        const PopupMenuItem(
                          value: 'pause',
                          child: Text('Pause'),
                        ),
                      if (chosen.any((c) => !c.isActive))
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
            : AppBar(
                title: _searching
                    ? TextField(
                        controller: _search,
                        autofocus: true,
                        decoration: const InputDecoration(
                          hintText:
                              'Search name, provider or amount (e.g. <=50)',
                          filled: false,
                          border: InputBorder.none,
                        ),
                        onChanged: ref
                            .read(commitmentFilterProvider.notifier)
                            .setQuery,
                      )
                    : const Text('Commitments'),
                actions: [
                  if (hasAny) ...[
                    if (_searching)
                      IconButton(
                        tooltip: 'Close search',
                        icon: const Icon(Icons.close),
                        onPressed: _stopSearching,
                      )
                    else
                      IconButton(
                        tooltip: 'Search',
                        icon: Badge(
                          isLabelVisible: filter.query.trim().isNotEmpty,
                          child: const Icon(Icons.search),
                        ),
                        onPressed: () => setState(() => _searching = true),
                      ),
                    IconButton(
                      tooltip: 'Filter',
                      icon: Badge(
                        isLabelVisible: filter.hasFilters,
                        child: const Icon(Icons.filter_list),
                      ),
                      onPressed: () => showModalBottomSheet<void>(
                        useRootNavigator: true,
                        context: context,
                        isScrollControlled: true,
                        showDragHandle: true,
                        builder: (_) => const CommitmentFilterSheet(),
                      ),
                    ),
                  ],
                ],
              ),
        body: all.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (error, stack) =>
              const Center(child: Text('Commitments could not be loaded.')),
          data: (everything) {
            if (everything.isEmpty) {
              return EmptyState(
                icon: Icons.event_available_outlined,
                title: 'No commitments yet',
                message:
                    'Add bills, instalments and subscriptions to see what '
                    'is due and record payments.',
                action: FilledButton.icon(
                  onPressed: () => context.push(AppRoutes.addCommitment),
                  icon: const Icon(Icons.add),
                  label: const Text('Add commitment'),
                ),
              );
            }
            final items = shown.asData?.value ?? const <LedgerCommitment>[];
            if (items.isEmpty) {
              return EmptyState(
                icon: Icons.search_off_outlined,
                title: 'Nothing matches your search or filters.',
                action: TextButton(
                  onPressed: () {
                    _search.clear();
                    ref
                        .read(commitmentFilterProvider.notifier)
                        .set(const CommitmentFilter());
                    setState(() => _searching = false);
                  },
                  child: const Text('Clear search and filters'),
                ),
              );
            }
            final sections = groupCommitments(items, today);
            return ListView(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 96),
              children: [
                for (final section in sections) ...[
                  SectionHeader(
                    title: section.title,
                    padding: const EdgeInsets.fromLTRB(4, 16, 4, 8),
                  ),
                  MenuGroup(
                    dividerIndent: RowTile.dividerIndent,
                    children: [
                      for (final item in section.items)
                        SelectionRow(
                          key: ValueKey('select-${item.id}'),
                          selected: _selected.contains(item.id),
                          selecting: _selecting,
                          onLongPress: () =>
                              _selecting ? _toggle(item.id) : _start(item.id),
                          child: _CommitmentTile(
                            item: item,
                            today: today,
                            onTap: _selecting ? () => _toggle(item.id) : null,
                          ),
                        ),
                    ],
                  ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}

class CommitmentSection {
  const CommitmentSection(this.title, this.items);
  final String title;
  final List<LedgerCommitment> items;
}

/// Splits [items] (already ordered by next due date) into display sections.
List<CommitmentSection> groupCommitments(
  List<LedgerCommitment> items,
  DateTime today,
) {
  final overdue = <LedgerCommitment>[];
  final dueToday = <LedgerCommitment>[];
  final coming = <LedgerCommitment>[];
  final finished = <LedgerCommitment>[];
  final paused = <LedgerCommitment>[];
  for (final item in items) {
    final next = item.nextDueDate;
    if (!item.isActive) {
      paused.add(item);
    } else if (next == null) {
      finished.add(item);
    } else if (next.isBefore(today)) {
      overdue.add(item);
    } else if (next == today) {
      dueToday.add(item);
    } else {
      coming.add(item);
    }
  }
  return [
    if (overdue.isNotEmpty) CommitmentSection('Overdue', overdue),
    if (dueToday.isNotEmpty) CommitmentSection('Due today', dueToday),
    if (coming.isNotEmpty) CommitmentSection('Coming up', coming),
    if (finished.isNotEmpty) CommitmentSection('Nothing left to pay', finished),
    if (paused.isNotEmpty) CommitmentSection('Paused', paused),
  ];
}

class _CommitmentTile extends StatelessWidget {
  const _CommitmentTile({required this.item, required this.today, this.onTap});

  final LedgerCommitment item;
  final DateTime today;

  /// Replaces opening the commitment (while rows are being selected).
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final next = item.nextDueDate;
    final status = next == null
        ? null
        : deriveScheduleStatus(
            skipped: false,
            expectedMinor: 1,
            paidMinor: 0,
            dueDate: next,
            today: today,
          );
    final rule = describeRule(item.rule, item.frequency);
    final color = status == null
        ? Theme.of(context).colorScheme.primary
        : statusColor(context, status);
    return RowTile(
      leading: IconTile(
        icon: status == null ? Icons.check_circle_outline : statusIcon(status),
        color: color,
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
      onTap: onTap ?? () => context.push(AppRoutes.commitment(item.id)),
    );
  }
}
