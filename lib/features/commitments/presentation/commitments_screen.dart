import 'package:finance_planner/app/router/app_router.dart';
import 'package:finance_planner/core/dates/local_date.dart';
import 'package:finance_planner/core/money/money.dart';
import 'package:finance_planner/core/widgets/list_widgets.dart';
import 'package:finance_planner/core/widgets/menu_group.dart';
import 'package:finance_planner/core/widgets/money_text.dart';
import 'package:finance_planner/features/commitments/data/commitment_providers.dart';
import 'package:finance_planner/features/commitments/domain/commitment_filter.dart';
import 'package:finance_planner/features/commitments/domain/commitment_models.dart';
import 'package:finance_planner/features/commitments/domain/schedule_status.dart';
import 'package:finance_planner/features/commitments/presentation/commitment_filter_sheet.dart';
import 'package:finance_planner/features/commitments/presentation/commitment_format.dart';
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
    return Scaffold(
      appBar: AppBar(
        title: _searching
            ? TextField(
                controller: _search,
                autofocus: true,
                decoration: const InputDecoration(
                  hintText: 'Search name, provider or amount (e.g. <=50)',
                  filled: false,
                  border: InputBorder.none,
                ),
                onChanged: ref.read(commitmentFilterProvider.notifier).setQuery,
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
                      _CommitmentTile(item: item, today: today),
                  ],
                ),
              ],
            ],
          );
        },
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
  const _CommitmentTile({required this.item, required this.today});

  final LedgerCommitment item;
  final DateTime today;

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
      onTap: () => context.push(AppRoutes.commitment(item.id)),
    );
  }
}
