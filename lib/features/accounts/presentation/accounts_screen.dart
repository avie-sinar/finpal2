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
            return const Center(child: Text('No accounts yet.'));
          }
          final active = [
            for (final i in items)
              if (!i.account.isArchived) i
          ];
          final archived = [
            for (final i in items)
              if (i.account.isArchived) i
          ];
          return ListView(
            padding: const EdgeInsets.only(bottom: 96),
            children: [
              for (final item in active) _tile(context, item),
              if (archived.isNotEmpty) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 24, 16, 8),
                  child: Text(
                    'Archived',
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                ),
                for (final item in archived) _tile(context, item),
              ],
            ],
          );
        },
      ),
    );
  }

  Widget _tile(BuildContext context, AccountBalance item) {
    final account = item.account;
    return ListTile(
      leading: Icon(_iconFor(account.type)),
      title: Text(account.name),
      subtitle: Text('${account.type.label} · ${account.currencyCode}'),
      trailing: MoneyText(
        item.balance,
        tone: item.balance.isNegative ? MoneyTone.expense : MoneyTone.neutral,
      ),
      onTap: () => _openEditor(context, account),
    );
  }

  IconData _iconFor(AccountType type) => switch (type) {
        AccountType.cash => Icons.payments_outlined,
        AccountType.bank => Icons.account_balance_outlined,
        AccountType.ewallet => Icons.phone_android_outlined,
        AccountType.card => Icons.credit_card_outlined,
        AccountType.savings => Icons.savings_outlined,
      };
}
