import 'package:finance_planner/core/dates/local_date.dart';
import 'package:finance_planner/core/money/money.dart';
import 'package:finance_planner/features/accounts/data/account_repository.dart';
import 'package:finance_planner/features/accounts/domain/finance_account.dart';
import 'package:finance_planner/features/commitments/data/commitment_providers.dart';
import 'package:finance_planner/features/commitments/domain/commitment_models.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Records a payment against one schedule row. Pops with `true` when saved.
class PaySheet extends ConsumerStatefulWidget {
  const PaySheet({required this.commitment, required this.schedule, super.key});

  final LedgerCommitment commitment;
  final ScheduleItem schedule;

  @override
  ConsumerState<PaySheet> createState() => _PaySheetState();
}

class _PaySheetState extends ConsumerState<PaySheet> {
  late final TextEditingController _amount;
  final _notes = TextEditingController();
  late DateTime _date;
  String? _accountId;
  bool _busy = false;
  String? _error;
  String? _amountError;

  String get _currency => widget.commitment.currencyCode;

  @override
  void initState() {
    super.initState();
    _amount = TextEditingController(
      text: Money(
        widget.schedule.outstanding,
        currencyCode: _currency,
      ).toDecimalString(),
    );
    _date = dateOnly(DateTime.now());
    _accountId = widget.commitment.accountId;
  }

  @override
  void dispose() {
    _amount.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2000),
      lastDate: DateTime(now.year + 1, 12, 31),
    );
    if (picked != null) setState(() => _date = dateOnly(picked));
  }

  Future<void> _save(String? accountId) async {
    if (_busy) return;
    final Money amount;
    try {
      amount = Money.parse(_amount.text, currencyCode: _currency);
    } on FormatException {
      setState(
        () => _amountError = 'Enter the amount as a number, like 150.00',
      );
      return;
    }
    if (amount.minorUnits <= 0) {
      setState(() => _amountError = 'Enter an amount above zero');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _amountError = null;
    });
    final result = await ref
        .read(commitmentRepositoryProvider)
        .markPaid(
          PaymentInput(
            scheduleId: widget.schedule.id,
            amountMinor: amount.minorUnits,
            paidOn: _date,
            accountId: accountId,
            notes: _notes.text,
          ),
        );
    if (!mounted) return;
    result.when(
      ok: (_) => Navigator.of(context).pop(true),
      err: (failure) => setState(() {
        _busy = false;
        if (failure.message.toLowerCase().contains('amount')) {
          _amountError = failure.message;
        } else {
          _error = failure.message;
        }
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final all =
        ref.watch(accountsWithBalancesProvider).value ??
        const <AccountBalance>[];
    final accounts = [
      for (final item in all)
        if (!item.account.isArchived && item.account.currencyCode == _currency)
          item.account,
    ];
    final selected = accounts.any((a) => a.id == _accountId)
        ? _accountId
        : (accounts.isEmpty ? null : accounts.first.id);
    return Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        0,
        16,
        16 + MediaQuery.of(context).viewInsets.bottom,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Pay ${widget.commitment.name}',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            Text(
              'Due ${formatShortDate(widget.schedule.dueDate)}',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _amount,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              onChanged: (_) => setState(() => _amountError = null),
              decoration: InputDecoration(
                errorText: _amountError,
                labelText: 'Amount ($_currency)',
                helperText: widget.schedule.paidMinor > 0
                    ? 'Part of this due date is already paid'
                    : 'Change it to record a part payment',
              ),
            ),
            const SizedBox(height: 16),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.calendar_today_outlined),
              title: Text(formatShortDate(_date)),
              subtitle: const Text('Paid on'),
              onTap: _pickDate,
            ),
            const SizedBox(height: 8),
            if (accounts.isEmpty)
              Text(
                'No account in $_currency. Create one in More > Accounts.',
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              )
            else
              DropdownButtonFormField<String>(
                key: ValueKey('pay-account-$selected'),
                initialValue: selected,
                decoration: const InputDecoration(labelText: 'Paid from'),
                items: [
                  for (final account in accounts)
                    DropdownMenuItem(
                      value: account.id,
                      child: Text(account.name),
                    ),
                ],
                onChanged: (value) => setState(() => _accountId = value),
              ),
            const SizedBox(height: 16),
            TextField(
              controller: _notes,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(labelText: 'Notes (optional)'),
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
            const SizedBox(height: 16),
            FilledButton(
              onPressed: _busy || selected == null
                  ? null
                  : () => _save(selected),
              child: Text(_busy ? 'Saving...' : 'Record payment'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Shows [PaySheet]; true when a payment was saved.
Future<bool> showPaySheet(
  BuildContext context, {
  required LedgerCommitment commitment,
  required ScheduleItem schedule,
}) async {
  final saved = await showModalBottomSheet<bool>(
    useRootNavigator: true,
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => PaySheet(commitment: commitment, schedule: schedule),
  );
  return saved ?? false;
}
