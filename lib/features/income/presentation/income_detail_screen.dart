import 'package:finance_planner/app/router/app_router.dart';
import 'package:finance_planner/core/dates/local_date.dart';
import 'package:finance_planner/core/errors/result.dart';
import 'package:finance_planner/core/money/money.dart';
import 'package:finance_planner/core/widgets/amount_field.dart';
import 'package:finance_planner/core/widgets/app_card.dart';
import 'package:finance_planner/core/widgets/feedback.dart';
import 'package:finance_planner/core/widgets/list_widgets.dart';
import 'package:finance_planner/core/widgets/menu_group.dart';
import 'package:finance_planner/core/widgets/money_text.dart';
import 'package:finance_planner/features/commitments/presentation/commitment_format.dart';
import 'package:finance_planner/features/income/data/income_repository.dart';
import 'package:finance_planner/features/income/domain/income_models.dart';
import 'package:finance_planner/features/income/presentation/income_format.dart';
import 'package:finance_planner/features/income/presentation/receive_sheet.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

const int _collapsedRows = 6;

enum _RowAction { receive, skip, restore, undo, amount }

/// One recurring income: its details, what is still expected, and history.
class IncomeDetailScreen extends ConsumerStatefulWidget {
  const IncomeDetailScreen({required this.incomeId, super.key});

  final String incomeId;

  @override
  ConsumerState<IncomeDetailScreen> createState() => _IncomeDetailScreenState();
}

class _IncomeDetailScreenState extends ConsumerState<IncomeDetailScreen> {
  bool _showAllExpected = false;
  bool _showAllHistory = false;

  Future<void> _delete() async {
    final confirmed = await confirmAction(
      context,
      title: 'Delete recurring income?',
      message: 'Income you already recorded is kept as ordinary transactions.',
      confirmLabel: 'Delete',
    );
    if (!confirmed || !mounted) return;
    final repository = ref.read(incomeRepositoryProvider);
    final say = MessageSender.of(context);
    final result = await repository.softDelete(widget.incomeId);
    if (!mounted) return;
    result.when(
      ok: (_) {
        context.pop();
        say.show(
          'Recurring income deleted',
          actionLabel: 'Undo',
          onAction: () => repository.restore(widget.incomeId),
        );
      },
      err: (failure) => showMessage(
        context,
        'Could not delete: ${failure.message}',
        kind: MessageKind.error,
      ),
    );
  }

  Future<void> _setActive(bool active) async {
    final result = await ref
        .read(incomeRepositoryProvider)
        .setActive(widget.incomeId, active: active);
    if (!mounted) return;
    _report(result);
  }

  void _report(Result<Object?> result) {
    if (!mounted) return;
    final text = failureText(result);
    if (text != null) showMessage(context, text, kind: MessageKind.error);
  }

  Future<void> _openRow(
    IncomeItem income,
    IncomeDue due,
    DateTime today,
  ) async {
    final status = incomeStatus(due, today);
    final action = await showModalBottomSheet<_RowAction>(
      useRootNavigator: true,
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(formatShortDate(due.dueDate)),
              subtitle: Text(status.label),
              trailing: MoneyText(
                Money(
                  due.receivedAmountMinor ?? due.expectedAmountMinor,
                  currencyCode: income.currencyCode,
                ),
              ),
            ),
            const Divider(height: 1),
            if (status.isOpen)
              ListTile(
                leading: const Icon(Icons.download_done_outlined),
                title: const Text('Mark received'),
                onTap: () => Navigator.of(sheetContext).pop(_RowAction.receive),
              ),
            if (status.isOpen)
              ListTile(
                leading: const Icon(Icons.edit_outlined),
                title: const Text('Change amount for this date'),
                onTap: () => Navigator.of(sheetContext).pop(_RowAction.amount),
              ),
            if (status.isOpen)
              ListTile(
                leading: const Icon(Icons.skip_next_outlined),
                title: const Text('Skip this date'),
                onTap: () => Navigator.of(sheetContext).pop(_RowAction.skip),
              ),
            if (status == IncomeStatus.skipped)
              ListTile(
                leading: const Icon(Icons.undo),
                title: const Text('Expect this date again'),
                onTap: () => Navigator.of(sheetContext).pop(_RowAction.restore),
              ),
            if (status == IncomeStatus.received)
              ListTile(
                leading: const Icon(Icons.undo),
                title: Text(
                  'Undo (received ${formatShortDate(due.receivedOn!)})',
                ),
                subtitle: const Text('The income it created is removed too'),
                onTap: () => Navigator.of(sheetContext).pop(_RowAction.undo),
              ),
          ],
        ),
      ),
    );
    if (action == null || !mounted) return;
    final repository = ref.read(incomeRepositoryProvider);
    switch (action) {
      case _RowAction.receive:
        await showReceiveSheet(context, income: income, due: due);
      case _RowAction.skip:
        _report(await repository.skip(due.id, skipped: true));
      case _RowAction.restore:
        _report(await repository.skip(due.id, skipped: false));
      case _RowAction.amount:
        await _changeAmount(income, due);
      case _RowAction.undo:
        final confirmed = await confirmAction(
          context,
          title: 'Undo this receipt?',
          message: 'The income transaction it created is removed too.',
          confirmLabel: 'Undo receipt',
        );
        if (!confirmed || !mounted) return;
        _report(await repository.undoReceived(due.id));
    }
  }

  Future<void> _changeAmount(IncomeItem income, IncomeDue due) async {
    final controller = TextEditingController(
      text: Money(
        due.expectedAmountMinor,
        currencyCode: income.currencyCode,
      ).toDecimalString(),
    );
    final text = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Amount for this date'),
        content: AmountField(
          controller: controller,
          autofocus: true,
          decimals: currencyExponent(income.currencyCode),
          decoration: InputDecoration(
            labelText: 'Amount (${income.currencyCode})',
            helperText: 'Other dates keep the usual amount',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(controller.text),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (text == null || !mounted) return;
    final Money amount;
    try {
      amount = Money.parse(text, currencyCode: income.currencyCode);
    } on FormatException {
      showMessage(context, 'Enter the amount as a number, like 5000.00');
      return;
    }
    _report(
      await ref
          .read(incomeRepositoryProvider)
          .setDueAmount(due.id, amount.minorUnits),
    );
  }

  @override
  Widget build(BuildContext context) {
    final detail = ref.watch(incomeDetailProvider(widget.incomeId));
    return detail.when(
      loading: () => Scaffold(
        appBar: AppBar(),
        body: const Center(child: CircularProgressIndicator()),
      ),
      error: (error, stack) => Scaffold(
        appBar: AppBar(),
        body: const Center(
          child: Text('The recurring income could not be loaded.'),
        ),
      ),
      data: (data) {
        if (data == null) {
          return Scaffold(
            appBar: AppBar(),
            body: const Center(
              child: Text('This recurring income no longer exists.'),
            ),
          );
        }
        return _body(context, data);
      },
    );
  }

  Widget _body(BuildContext context, IncomeDetail data) {
    final income = data.item;
    final today = dateOnly(DateTime.now());
    final expected = <IncomeDue>[];
    final history = <IncomeDue>[];
    for (final due in data.dues) {
      if (incomeStatus(due, today).isOpen) {
        expected.add(due);
      } else {
        history.add(due);
      }
    }
    final historyNewestFirst = history.reversed.toList();
    final shownExpected = _showAllExpected
        ? expected
        : expected.take(_collapsedRows).toList();
    final shownHistory = _showAllHistory
        ? historyNewestFirst
        : historyNewestFirst.take(_collapsedRows).toList();
    return Scaffold(
      appBar: AppBar(
        title: Text(income.name),
        actions: [
          IconButton(
            icon: const Icon(Icons.edit_outlined),
            tooltip: 'Edit',
            onPressed: () => context.push(AppRoutes.editIncome(income.id)),
          ),
          PopupMenuButton<String>(
            onSelected: (value) {
              if (value == 'toggle') _setActive(!income.isActive);
              if (value == 'delete') _delete();
            },
            itemBuilder: (_) => [
              PopupMenuItem(
                value: 'toggle',
                child: Text(income.isActive ? 'Pause' : 'Resume'),
              ),
              const PopupMenuItem(value: 'delete', child: Text('Delete')),
            ],
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          MenuGroup(
            dividerIndent: 16,
            children: [
              InfoRow(
                label: 'Amount',
                trailing: MoneyText(
                  Money(
                    income.expectedAmountMinor,
                    currencyCode: income.currencyCode,
                  ),
                ),
              ),
              InfoRow(
                label: 'Repeats',
                value: describeRule(income.rule, income.frequency),
              ),
              InfoRow(
                label: 'Starts',
                value: formatShortDate(income.startDate),
              ),
              if (income.endDate != null)
                InfoRow(label: 'Ends', value: formatShortDate(income.endDate!)),
              InfoRow(label: 'Received into', value: income.accountName),
              InfoRow(
                label: 'Counts as',
                value: income.isSalary ? 'Salary' : 'Extra income',
              ),
              InfoRow(label: 'Notes', value: income.note),
            ],
          ),
          if (!income.isActive) ...[
            const SizedBox(height: 12),
            const MenuGroup(
              children: [
                RowTile(
                  leading: IconTile(
                    icon: Icons.pause_circle_outline,
                    color: Color(0xFFF59E0B),
                    size: 40,
                  ),
                  title: 'Paused',
                  subtitle: 'It is left out of your expected income.',
                ),
              ],
            ),
          ],
          const SectionHeader(title: 'Expected'),
          if (expected.isEmpty)
            const AppCard(child: Text('Nothing is expected right now'))
          else
            MenuGroup(
              dividerIndent: RowTile.dividerIndent,
              children: [
                for (final due in shownExpected) _rowTile(income, due, today),
              ],
            ),
          if (expected.length > _collapsedRows)
            TextButton(
              onPressed: () =>
                  setState(() => _showAllExpected = !_showAllExpected),
              child: Text(
                _showAllExpected ? 'Show fewer' : 'Show all ${expected.length}',
              ),
            ),
          if (history.isNotEmpty) ...[
            const SectionHeader(title: 'History'),
            MenuGroup(
              dividerIndent: RowTile.dividerIndent,
              children: [
                for (final due in shownHistory) _rowTile(income, due, today),
              ],
            ),
            if (history.length > _collapsedRows)
              TextButton(
                onPressed: () =>
                    setState(() => _showAllHistory = !_showAllHistory),
                child: Text(
                  _showAllHistory ? 'Show fewer' : 'Show all ${history.length}',
                ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _rowTile(IncomeItem income, IncomeDue due, DateTime today) {
    final status = incomeStatus(due, today);
    final color = status.color(Theme.of(context).colorScheme);
    final amount = due.receivedAmountMinor ?? due.expectedAmountMinor;
    return RowTile(
      leading: IconTile(icon: status.icon, color: color, size: 40),
      title: formatShortDate(due.dueDate),
      subtitle: status.label,
      subtitleColor: color,
      trailing: status == IncomeStatus.skipped
          ? null
          : MoneyText(
              Money(amount, currencyCode: income.currencyCode),
              style: Theme.of(
                context,
              ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
            ),
      onTap: () => _openRow(income, due, today),
    );
  }
}
