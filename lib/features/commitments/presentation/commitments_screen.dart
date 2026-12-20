import 'package:finance_planner/app/router/app_router.dart';
import 'package:finance_planner/core/dates/local_date.dart';
import 'package:finance_planner/core/money/money.dart';
import 'package:finance_planner/core/widgets/money_text.dart';
import 'package:finance_planner/features/commitments/data/commitment_providers.dart';
import 'package:finance_planner/features/commitments/domain/commitment_models.dart';
import 'package:finance_planner/features/commitments/domain/schedule_status.dart';
import 'package:finance_planner/features/commitments/presentation/commitment_format.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// The commitments tab: what is overdue, due today and coming up.
class CommitmentsScreen extends ConsumerWidget {
  const CommitmentsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final commitments = ref.watch(commitmentListProvider);
    final today = dateOnly(DateTime.now());
    return Scaffold(
      appBar: AppBar(title: const Text('Commitments')),
      body: commitments.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, stack) =>
            const Center(child: Text('Commitments could not be loaded.')),
        data: (items) {
          if (items.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.event_available_outlined, size: 48),
                    const SizedBox(height: 16),
                    Text(
                      'No commitments yet',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Add bills, instalments and subscriptions to see what '
                      'is due and record payments.',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 16),
                    FilledButton.icon(
                      onPressed: () => context.push(AppRoutes.addCommitment),
                      icon: const Icon(Icons.add),
                      label: const Text('Add commitment'),
                    ),
                  ],
                ),
              ),
            );
          }
          final sections = groupCommitments(items, today);
          return ListView(
            padding: const EdgeInsets.only(bottom: 96),
            children: [
              for (final section in sections) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
                  child: Text(
                    section.title,
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                ),
                for (final item in section.items)
                  _CommitmentTile(item: item, today: today),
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
    return ListTile(
      leading: Icon(
        status == null ? Icons.check_circle_outline : statusIcon(status),
        color: status == null ? null : statusColor(context, status),
      ),
      title: Text(item.name),
      subtitle: Text(
        next == null ? rule : '$rule · next ${formatShortDate(next)}',
      ),
      trailing: MoneyText(
        Money(item.expectedAmountMinor, currencyCode: item.currencyCode),
      ),
      onTap: () => context.push(AppRoutes.commitment(item.id)),
    );
  }
}
