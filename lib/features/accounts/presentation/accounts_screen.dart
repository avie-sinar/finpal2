import 'package:finance_planner/core/widgets/list_widgets.dart';
import 'package:finance_planner/core/widgets/menu_group.dart';
import 'package:finance_planner/core/widgets/money_text.dart';
import 'package:finance_planner/features/accounts/data/account_repository.dart';
import 'package:finance_planner/features/accounts/domain/finance_account.dart';
import 'package:finance_planner/features/accounts/presentation/account_editor_sheet.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

class AccountsScreen extends ConsumerWidget {
  const AccountsScreen({super.key});

  Future<void> _openEditor(BuildContext context, [FinanceAccount? account]) {
    return showModalBottomSheet<void>(
      useRootNavigator: true,
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => AccountEditorSheet(account: account),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final accounts = ref.watch(accountsWithBalancesProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Accounts')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openEditor(context),
        icon: const Icon(Icons.add),
        label: const Text('New account'),
      ),
      body: accounts.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, stack) =>
            const Center(child: Text('Accounts could not be loaded.')),
        data: (items) {
          if (items.isEmpty) {
            return const EmptyState(
              icon: Icons.account_balance_wallet_outlined,
              title: 'No accounts yet.',
            );
          }
          final active = [
            for (final i in items)
              if (!i.account.isArchived) i,
          ];
          final archived = [
            for (final i in items)
              if (i.account.isArchived) i,
          ];
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
            children: [
              if (active.isNotEmpty)
                MenuGroup(
                  dividerIndent: RowTile.dividerIndent,
                  children: [for (final item in active) _tile(context, item)],
                ),
              if (archived.isNotEmpty) ...[
                const SectionHeader(title: 'Archived'),
                MenuGroup(
                  dividerIndent: RowTile.dividerIndent,
                  children: [for (final item in archived) _tile(context, item)],
                ),
              ],
            ],
          );
        },
      ),
    );
  }

  Widget _tile(BuildContext context, AccountBalance item) {
    final account = item.account;
    return RowTile(
      leading: IconTile(
        icon: _iconFor(account.type),
        color: _colorFor(account.type),
        size: 40,
      ),
      title: account.name,
      subtitle: '${account.type.label} · ${account.currencyCode}',
      trailing: MoneyText(
        item.balance,
        style: Theme.of(
          context,
        ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
        tone: item.balance.isNegative ? MoneyTone.expense : MoneyTone.neutral,
      ),
      onTap: () => _openEditor(context, account),
    );
  }

  Color _colorFor(AccountType type) => switch (type) {
    AccountType.cash => const Color(0xFF22C55E),
    AccountType.bank => const Color(0xFF3B82F6),
    AccountType.ewallet => const Color(0xFFA855F7),
    AccountType.card => const Color(0xFFF59E0B),
    AccountType.savings => const Color(0xFF14B8A6),
  };

  IconData _iconFor(AccountType type) => switch (type) {
    AccountType.cash => Icons.payments_outlined,
    AccountType.bank => Icons.account_balance_outlined,
    AccountType.ewallet => Icons.phone_android_outlined,
    AccountType.card => Icons.credit_card_outlined,
    AccountType.savings => Icons.savings_outlined,
  };
}
