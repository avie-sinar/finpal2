import 'package:finance_planner/app/router/app_router.dart';
import 'package:finance_planner/core/dates/local_date.dart';
import 'package:finance_planner/core/errors/result.dart';
import 'package:finance_planner/core/money/money.dart';
import 'package:finance_planner/core/widgets/app_card.dart';
import 'package:finance_planner/core/widgets/feedback.dart';
import 'package:finance_planner/core/widgets/list_widgets.dart';
import 'package:finance_planner/core/widgets/menu_group.dart';
import 'package:finance_planner/core/widgets/money_text.dart';
import 'package:finance_planner/features/commitments/data/commitment_providers.dart';
import 'package:finance_planner/features/commitments/domain/commitment_models.dart';
import 'package:finance_planner/features/commitments/domain/schedule_status.dart';
import 'package:finance_planner/features/commitments/presentation/commitment_documents_section.dart';
import 'package:finance_planner/features/commitments/presentation/commitment_format.dart';
import 'package:finance_planner/features/commitments/presentation/pay_sheet.dart';
import 'package:finance_planner/features/reminders/domain/reminder_models.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

const int _collapsedRows = 6;

enum _RowAction { pay, skip, restore, move, amount }

/// One commitment: its details, what is left to pay, and its history.
class CommitmentDetailScreen extends ConsumerStatefulWidget {
  const CommitmentDetailScreen({required this.commitmentId, super.key});

  final String commitmentId;

  @override
  ConsumerState<CommitmentDetailScreen> createState() =>
      _CommitmentDetailScreenState();
}

class _CommitmentDetailScreenState
    extends ConsumerState<CommitmentDetailScreen> {
  bool _showAllToPay = false;
  bool _showAllHistory = false;

  Future<void> _delete() async {
    final confirmed = await confirmAction(
      context,
      title: 'Delete commitment?',
      message: 'Its payments are kept as ordinary transactions.',
      confirmLabel: 'Delete',
    );
    if (!confirmed || !mounted) return;
    final repository = ref.read(commitmentRepositoryProvider);
    final messenger = ScaffoldMessenger.of(context);
    final result = await repository.softDelete(widget.commitmentId);
    if (!mounted) return;
    result.when(
      ok: (_) {
        context.pop();
        messenger
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              // A message with an action stays on screen unless told otherwise.
              persist: false,
              content: const Text('Commitment deleted'),
              action: SnackBarAction(
                label: 'Undo',
                onPressed: () => repository.restore(widget.commitmentId),
              ),
            ),
          );
      },
      err: (failure) =>
          showMessage(context, 'Could not delete: ${failure.message}'),
    );
  }

  Future<void> _setActive(bool active) async {
    final result = await ref
        .read(commitmentRepositoryProvider)
        .setActive(widget.commitmentId, active: active);
    if (!mounted) return;
    final text = failureText(result);
    if (text != null) showMessage(context, text);
  }

  Future<void> _openRow(
    LedgerCommitment commitment,
    ScheduleItem row,
    DateTime today,
  ) async {
    final status = row.statusOn(today);
    final action = await showModalBottomSheet<_RowAction>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                title: Text(formatShortDate(row.dueDate)),
                subtitle: Text(status.label),
                trailing: MoneyText(
                  Money(
                    row.expectedMinor,
                    currencyCode: commitment.currencyCode,
                  ),
                ),
              ),
              const Divider(height: 1),
              if (status.isOutstanding)
                ListTile(
                  leading: const Icon(Icons.payments_outlined),
                  title: const Text('Record payment'),
                  onTap: () => Navigator.of(sheetContext).pop(_RowAction.pay),
                ),
              if (status == ScheduleStatus.skipped)
                ListTile(
                  leading: const Icon(Icons.undo),
                  title: const Text('Restore this due date'),
                  onTap: () =>
                      Navigator.of(sheetContext).pop(_RowAction.restore),
                ),
              if (row.paidMinor == 0 && status != ScheduleStatus.skipped)
                ListTile(
                  leading: const Icon(Icons.skip_next_outlined),
                  title: const Text('Skip this due date'),
                  onTap: () => Navigator.of(sheetContext).pop(_RowAction.skip),
                ),
              if (row.paidMinor == 0 && status != ScheduleStatus.skipped)
                ListTile(
                  leading: const Icon(Icons.edit_calendar_outlined),
                  title: const Text('Move due date'),
                  onTap: () => Navigator.of(sheetContext).pop(_RowAction.move),
                ),
              if (row.paidMinor == 0 && status != ScheduleStatus.skipped)
                ListTile(
                  leading: const Icon(Icons.edit_outlined),
                  title: const Text('Change amount for this date'),
                  onTap: () =>
                      Navigator.of(sheetContext).pop(_RowAction.amount),
                ),
              for (final payment in row.payments)
                ListTile(
                  leading: const Icon(Icons.check_circle_outline),
                  title: Text('Paid ${formatShortDate(payment.paidOn)}'),
                  subtitle: MoneyText(
                    Money(
                      payment.amountMinor,
                      currencyCode: commitment.currencyCode,
                    ),
                  ),
                  trailing: TextButton(
                    onPressed: () => _undo(sheetContext, payment),
                    child: const Text('Undo'),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    if (action == null || !mounted) return;
    final repository = ref.read(commitmentRepositoryProvider);
    switch (action) {
      case _RowAction.pay:
        await showPaySheet(context, commitment: commitment, schedule: row);
      case _RowAction.skip:
        _report(await repository.skip(row.id, skipped: true));
      case _RowAction.restore:
        _report(await repository.skip(row.id, skipped: false));
      case _RowAction.move:
        final picked = await showDatePicker(
          context: context,
          initialDate: row.dueDate,
          firstDate: DateTime(2000),
          lastDate: DateTime(DateTime.now().year + 5, 12, 31),
        );
        if (picked == null) return;
        _report(await repository.adjustDueDate(row.id, dateOnly(picked)));
      case _RowAction.amount:
        await _changeAmount(commitment, row);
    }
  }

  void _report(Result<Object?> result) {
    if (!mounted) return;
    final text = failureText(result);
    if (text != null) showMessage(context, text);
  }

  Future<void> _undo(BuildContext sheetContext, PaymentItem payment) async {
    final confirmed = await confirmAction(
      sheetContext,
      title: 'Undo this payment?',
      message: 'The expense it created is removed too.',
      confirmLabel: 'Undo payment',
    );
    if (!confirmed || !sheetContext.mounted) return;
    final result = await ref
        .read(commitmentRepositoryProvider)
        .undoPayment(payment.id);
    if (!sheetContext.mounted) return;
    Navigator.of(sheetContext).pop();
    _report(result);
  }

  Future<void> _changeAmount(
    LedgerCommitment commitment,
    ScheduleItem row,
  ) async {
    final controller = TextEditingController(
      text: Money(
        row.expectedMinor,
        currencyCode: commitment.currencyCode,
      ).toDecimalString(),
    );
    final text = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Amount for this date'),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            labelText: 'Amount (${commitment.currencyCode})',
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
      amount = Money.parse(text, currencyCode: commitment.currencyCode);
    } on FormatException {
      showMessage(context, 'Enter the amount as a number, like 150.00');
      return;
    }
    _report(
      await ref
          .read(commitmentRepositoryProvider)
          .setScheduleAmount(row.id, amount.minorUnits),
    );
  }

  @override
  Widget build(BuildContext context) {
    final detail = ref.watch(commitmentDetailProvider(widget.commitmentId));
    return detail.when(
      loading: () => Scaffold(
        appBar: AppBar(),
        body: const Center(child: CircularProgressIndicator()),
      ),
      error: (error, stack) => Scaffold(
        appBar: AppBar(),
        body: const Center(child: Text('The commitment could not be loaded.')),
      ),
      data: (data) {
        if (data == null) {
          return Scaffold(
            appBar: AppBar(),
            body: const Center(
              child: Text('This commitment no longer exists.'),
            ),
          );
        }
        return _body(context, data);
      },
    );
  }

  Widget _body(BuildContext context, CommitmentDetail data) {
    final commitment = data.commitment;
    final today = dateOnly(DateTime.now());
    final toPay = <ScheduleItem>[];
    final history = <ScheduleItem>[];
    for (final row in data.schedules) {
      if (row.statusOn(today).isOutstanding) {
        toPay.add(row);
      } else {
        history.add(row);
      }
    }
    final historyNewestFirst = history.reversed.toList();
    final shownToPay = _showAllToPay
        ? toPay
        : toPay.take(_collapsedRows).toList();
    final shownHistory = _showAllHistory
        ? historyNewestFirst
        : historyNewestFirst.take(_collapsedRows).toList();
    final money = Money(
      commitment.expectedAmountMinor,
      currencyCode: commitment.currencyCode,
    );

    return Scaffold(
      appBar: AppBar(
        title: Text(commitment.name),
        actions: [
          IconButton(
            icon: const Icon(Icons.edit_outlined),
            tooltip: 'Edit',
            onPressed: () =>
                context.push(AppRoutes.editCommitment(commitment.id)),
          ),
          PopupMenuButton<String>(
            onSelected: (value) {
              if (value == 'toggle') _setActive(!commitment.isActive);
              if (value == 'delete') _delete();
            },
            itemBuilder: (_) => [
              PopupMenuItem(
                value: 'toggle',
                child: Text(commitment.isActive ? 'Pause' : 'Resume'),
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
              InfoRow(label: 'Amount', trailing: MoneyText(money)),
              InfoRow(
                label: 'Repeats',
                value: describeRule(commitment.rule, commitment.frequency),
              ),
              InfoRow(
                label: 'Starts',
                value: formatShortDate(commitment.startDate),
              ),
              if (commitment.endDate != null)
                InfoRow(
                  label: 'Ends',
                  value: formatShortDate(commitment.endDate!),
                ),
              if (commitment.rule.occurrenceCount != null)
                InfoRow(
                  label: 'Ends after',
                  value: '${commitment.rule.occurrenceCount} payments',
                ),
              InfoRow(label: 'Account', value: commitment.accountName),
              InfoRow(label: 'Category', value: commitment.categoryName),
              InfoRow(label: 'Provider', value: commitment.provider),
              InfoRow(label: 'Payment method', value: commitment.paymentMethod),
              InfoRow(label: 'Notes', value: commitment.description),
              InfoRow(
                label: 'Reminders',
                value: _reminderText(commitment.reminderJson),
              ),
            ],
          ),
          if (!commitment.isActive) ...[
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
                  subtitle: 'No new due dates are added while paused.',
                ),
              ],
            ),
          ],
          const SectionHeader(title: 'To pay'),
          if (toPay.isEmpty)
            const AppCard(child: Text('Nothing left to pay right now'))
          else
            MenuGroup(
              dividerIndent: RowTile.dividerIndent,
              children: [
                for (final row in shownToPay) _rowTile(commitment, row, today),
              ],
            ),
          if (toPay.length > _collapsedRows)
            TextButton(
              onPressed: () => setState(() => _showAllToPay = !_showAllToPay),
              child: Text(
                _showAllToPay ? 'Show fewer' : 'Show all ${toPay.length}',
              ),
            ),
          CommitmentDocumentsSection(commitmentId: commitment.id),
          if (history.isNotEmpty) ...[
            const SectionHeader(title: 'History'),
            MenuGroup(
              dividerIndent: RowTile.dividerIndent,
              children: [
                for (final row in shownHistory)
                  _rowTile(commitment, row, today),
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

  Widget _rowTile(
    LedgerCommitment commitment,
    ScheduleItem row,
    DateTime today,
  ) {
    final status = row.statusOn(today);
    final color = statusColor(context, status);
    final partial = status == ScheduleStatus.partial;
    final amount = status.isOutstanding ? row.outstanding : row.paidMinor;
    return RowTile(
      leading: IconTile(icon: statusIcon(status), color: color, size: 40),
      title: formatShortDate(row.dueDate),
      subtitle: partial ? 'Partly paid, still to pay' : status.label,
      subtitleColor: color,
      trailing: status == ScheduleStatus.skipped
          ? null
          : MoneyText(
              Money(amount, currencyCode: commitment.currencyCode),
              style: Theme.of(
                context,
              ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
            ),
      onTap: () => _openRow(commitment, row, today),
    );
  }

  static String _reminderText(String? json) {
    final prefs = CommitmentReminderPrefs.fromJson(json);
    if (!prefs.enabled) return 'Off';
    final lead = prefs.leadDays;
    if (lead == null) return 'On';
    if (lead == 0) return 'On the due date';
    return lead == 1 ? 'On, 1 day before' : 'On, $lead days before';
  }
}
