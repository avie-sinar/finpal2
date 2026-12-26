import 'package:finance_planner/app/router/app_router.dart';
import 'package:finance_planner/core/dates/local_date.dart';
import 'package:finance_planner/core/money/money.dart';
import 'package:finance_planner/core/widgets/list_widgets.dart';
import 'package:finance_planner/core/widgets/menu_group.dart';
import 'package:finance_planner/core/widgets/money_text.dart';
import 'package:finance_planner/features/commitments/presentation/commitment_format.dart';
import 'package:finance_planner/features/income/data/income_repository.dart';
import 'package:finance_planner/features/income/domain/income_models.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// More > Recurring income: salary, rent and other money you expect on a
/// schedule.
class IncomeScreen extends ConsumerWidget {
  const IncomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final incomes = ref.watch(incomeListProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Recurring income')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => context.push(AppRoutes.addIncome),
        icon: const Icon(Icons.add),
        label: const Text('Add income'),
      ),
      body: incomes.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, stack) =>
            const Center(child: Text('Recurring income could not be loaded.')),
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
    );
  }

  Widget _group(List<IncomeItem> items) => MenuGroup(
    dividerIndent: RowTile.dividerIndent,
    children: [for (final item in items) _IncomeTile(item: item)],
  );
}

class _IncomeTile extends StatelessWidget {
  const _IncomeTile({required this.item});

  final IncomeItem item;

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
      onTap: () => context.push(AppRoutes.income(item.id)),
    );
  }
}
