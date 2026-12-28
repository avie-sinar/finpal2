import 'package:finance_planner/core/dates/local_date.dart';
import 'package:finance_planner/core/money/money.dart';
import 'package:finance_planner/core/money/money_input.dart';
import 'package:finance_planner/core/widgets/amount_field.dart';
import 'package:finance_planner/core/widgets/date_field.dart';
import 'package:finance_planner/features/savings/data/savings_repository.dart';
import 'package:finance_planner/features/savings/domain/savings_models.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Opens the sheet that adds money to a goal, or takes some out.
Future<bool> showDepositSheet(
  BuildContext context, {
  required GoalSummary goal,
  required bool withdraw,
}) async {
  final saved = await showModalBottomSheet<bool>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => DepositSheet(goal: goal, withdraw: withdraw),
  );
  return saved ?? false;
}

class DepositSheet extends ConsumerStatefulWidget {
  const DepositSheet({required this.goal, required this.withdraw, super.key});

  final GoalSummary goal;
  final bool withdraw;

  @override
  ConsumerState<DepositSheet> createState() => _DepositSheetState();
}

class _DepositSheetState extends ConsumerState<DepositSheet> {
  final _amount = TextEditingController();
  final _note = TextEditingController();
  DateTime _date = dateOnly(DateTime.now());
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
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

  Future<void> _save() async {
    if (_busy) return;
    final minor = parseMinorUnits(_amount.text, widget.goal.currencyCode);
    if (minor == null || minor <= 0) {
      setState(() => _error = 'Enter an amount above zero');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final result = await ref
        .read(savingsRepositoryProvider)
        .addDeposit(
          goalId: widget.goal.id,
          amountMinor: widget.withdraw ? -minor : minor,
          date: _date,
          note: _note.text,
        );
    if (!mounted) return;
    result.when(
      ok: (_) => Navigator.of(context).pop(true),
      err: (failure) => setState(() {
        _busy = false;
        _error = failure.message;
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final currency = widget.goal.currencyCode;
    final text = Theme.of(context).textTheme;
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
              widget.withdraw ? 'Take money out' : 'Add money',
              style: text.titleLarge,
            ),
            const SizedBox(height: 16),
            AmountField(
              controller: _amount,
              autofocus: true,
              decimals: currencyExponent(currency),
              decoration: InputDecoration(
                labelText: 'Amount ($currency)',
                errorText: _error,
              ),
              onChanged: (_) {
                if (_error != null) setState(() => _error = null);
              },
            ),
            const SizedBox(height: 12),
            DateField(label: 'Date', value: _date, onTap: _pickDate),
            const SizedBox(height: 12),
            TextField(
              controller: _note,
              decoration: const InputDecoration(labelText: 'Note (optional)'),
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: _busy ? null : _save,
              child: Text(widget.withdraw ? 'Take out' : 'Add'),
            ),
          ],
        ),
      ),
    );
  }
}
