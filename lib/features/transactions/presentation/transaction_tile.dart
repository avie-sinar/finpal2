import 'package:finance_planner/core/money/money.dart';
import 'package:finance_planner/core/theme/app_style.dart';
import 'package:finance_planner/core/widgets/category_icons.dart';
import 'package:finance_planner/core/widgets/money_text.dart';
import 'package:finance_planner/features/transactions/domain/ledger_transaction.dart';
import 'package:material_ui/material_ui.dart';

/// One row of the transaction list.
class TransactionTile extends StatelessWidget {
  const TransactionTile({required this.transaction, this.onTap, super.key});

  final LedgerTransaction transaction;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final tx = transaction;
    final colors = context.financeColors;
    final scheme = Theme.of(context).colorScheme;

    final Widget leading = tx.type == TxType.transfer
        ? Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: colors.transfer.withValues(alpha: 0.16),
            ),
            child: Icon(Icons.swap_horiz, color: colors.transfer, size: 22),
          )
        : CategoryAvatar(
            colorValue: tx.categoryColor,
            iconKey: tx.categoryIconKey,
          );

    final parts = <String>[
      if (tx.type == TxType.transfer)
        '${tx.accountName ?? 'Account'} to ${tx.toAccountName ?? 'account'}'
      else ...[
        tx.categoryName ?? 'Uncategorised',
        if (tx.accountName != null) tx.accountName!,
      ],
      if (tx.itemCount > 0) '${tx.itemCount} items',
    ];

    final (shown, tone) = switch (tx.type) {
      TxType.income => (tx.amount, MoneyTone.income),
      TxType.expense => (-tx.amount, MoneyTone.expense),
      TxType.transfer => (tx.amount, MoneyTone.transfer),
    };
    final foreign = tx.amount.currencyCode != tx.baseAmount.currencyCode;

    return ListTile(
      leading: leading,
      title: Text(tx.title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        parts.join(' · '),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          MoneyText(shown, tone: tone),
          if (foreign)
            MoneyText(
              Money(
                tx.baseAmount.minorUnits,
                currencyCode: tx.baseAmount.currencyCode,
              ),
              style: Theme.of(context)
                  .textTheme
                  .bodySmall
                  ?.copyWith(color: scheme.outline),
            ),
        ],
      ),
      onTap: onTap,
    );
  }
}
