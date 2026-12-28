import 'package:finance_planner/core/errors/result.dart';
import 'package:finance_planner/core/money/money.dart';
import 'package:finance_planner/core/money/money_input.dart';
import 'package:finance_planner/core/widgets/amount_field.dart';
import 'package:finance_planner/features/commitments/presentation/commitment_format.dart';
import 'package:finance_planner/features/planner/data/plan_repository.dart';
import 'package:finance_planner/features/planner/domain/plan_calculator.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

String _amountText(int minor, String currency) =>
    minor == 0 ? '' : Money(minor, currencyCode: currency).toDecimalString();

Widget _sheetFrame(BuildContext context, List<Widget> children) => SafeArea(
  child: Padding(
    padding: EdgeInsets.fromLTRB(
      16,
      0,
      16,
      16 + MediaQuery.viewInsetsOf(context).bottom,
    ),
    child: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    ),
  ),
);

/// Edits the four headline figures of a month.
class FiguresSheet extends ConsumerStatefulWidget {
  const FiguresSheet({required this.view, super.key});

  final PlanMonthView view;

  @override
  ConsumerState<FiguresSheet> createState() => _FiguresSheetState();
}

class _FiguresSheetState extends ConsumerState<FiguresSheet> {
  late final TextEditingController _salary;
  late final TextEditingController _extra;
  late final TextEditingController _savings;
  late final TextEditingController _investment;
  String? _error;
  final _badFields = <TextEditingController>{};
  bool _busy = false;

  String get _currency => widget.view.currencyCode;

  @override
  void initState() {
    super.initState();
    final f = widget.view.figures;
    _salary = TextEditingController(
      text: _amountText(f.salaryMinor, _currency),
    );
    _extra = TextEditingController(
      text: _amountText(f.extraIncomeMinor, _currency),
    );
    _savings = TextEditingController(
      text: _amountText(f.savingsTargetMinor, _currency),
    );
    _investment = TextEditingController(
      text: _amountText(f.investmentTargetMinor, _currency),
    );
  }

  @override
  void dispose() {
    _salary.dispose();
    _extra.dispose();
    _savings.dispose();
    _investment.dispose();
    super.dispose();
  }

  /// Empty means zero; anything else must be a valid amount.
  int? _read(TextEditingController c) =>
      c.text.trim().isEmpty ? 0 : parseMinorUnits(c.text, _currency);

  Future<void> _save() async {
    final values = [_salary, _extra, _savings, _investment].map(_read).toList();
    if (values.any((v) => v == null)) {
      setState(() {
        _badFields
          ..clear()
          ..addAll([
            for (final c in [_salary, _extra, _savings, _investment])
              if (_read(c) == null) c,
          ]);
      });
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _badFields.clear();
    });
    final result = await ref
        .read(planRepositoryProvider)
        .saveFigures(
          widget.view.month,
          // Figures that come from recurring income keep their stored value.
          salaryMinor: widget.view.figures.salaryFromIncome
              ? widget.view.figures.storedSalaryMinor
              : values[0]!,
          extraIncomeMinor: widget.view.figures.extraFromIncome
              ? widget.view.figures.storedExtraMinor
              : values[1]!,
          savingsTargetMinor: values[2]!,
          investmentTargetMinor: values[3]!,
        );
    if (!mounted) return;
    final text = failureText(result);
    if (text != null) {
      setState(() {
        _busy = false;
        _error = text;
      });
      return;
    }
    Navigator.of(context).pop(true);
  }

  Widget _field(
    TextEditingController c,
    String label, {
    bool fromIncome = false,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: AmountField(
      controller: c,
      enabled: !fromIncome,
      decimals: currencyExponent(_currency),
      onChanged: (_) => setState(() => _badFields.remove(c)),
      decoration: InputDecoration(
        labelText: '$label ($_currency)',
        helperText: fromIncome
            ? 'From Recurring income. Change it there, or skip a date to '
                  'leave it out of this month.'
            : null,
        helperMaxLines: 3,
        errorText: _badFields.contains(c)
            ? 'Enter an amount like 500.00, or leave blank'
            : null,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    return _sheetFrame(context, [
      Text(
        'Income and targets',
        style: Theme.of(context).textTheme.titleMedium,
      ),
      const SizedBox(height: 12),
      _field(
        _salary,
        'Salary',
        fromIncome: widget.view.figures.salaryFromIncome,
      ),
      _field(
        _extra,
        'Extra income',
        fromIncome: widget.view.figures.extraFromIncome,
      ),
      _field(_savings, 'Savings target'),
      _field(_investment, 'Investment target'),
      if (_error != null)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(
            _error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ),
      FilledButton(onPressed: _busy ? null : _save, child: const Text('Save')),
    ]);
  }
}

/// Adds or edits one planned expense.
class ItemSheet extends ConsumerStatefulWidget {
  const ItemSheet({required this.view, this.item, super.key});

  final PlanMonthView view;
  final PlannedItem? item;

  @override
  ConsumerState<ItemSheet> createState() => _ItemSheetState();
}

class _ItemSheetState extends ConsumerState<ItemSheet> {
  late final TextEditingController _name;
  late final TextEditingController _amount;
  String? _error;
  String? _amountError;
  bool _busy = false;

  String get _currency => widget.view.currencyCode;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: widget.item?.name ?? '');
    _amount = TextEditingController(
      text: _amountText(widget.item?.amountMinor ?? 0, _currency),
    );
  }

  @override
  void dispose() {
    _name.dispose();
    _amount.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final minor = parseMinorUnits(_amount.text, _currency);
    if (minor == null) {
      setState(() => _amountError = 'Enter an amount, for example 80.00');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _amountError = null;
    });
    final repo = ref.read(planRepositoryProvider);
    final item = widget.item;
    final Result<Object?> result = item == null
        ? await repo.addItem(
            widget.view.month,
            name: _name.text,
            amountMinor: minor,
          )
        : await repo.updateItem(
            item.id!,
            name: _name.text,
            amountMinor: minor,
            categoryId: item.categoryId,
          );
    if (!mounted) return;
    final text = failureText(result);
    if (text != null) {
      setState(() {
        _busy = false;
        _error = text;
      });
      return;
    }
    Navigator.of(context).pop(true);
  }

  Future<void> _delete() async {
    setState(() => _busy = true);
    await ref.read(planRepositoryProvider).deleteItem(widget.item!.id!);
    if (mounted) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.item != null;
    return _sheetFrame(context, [
      Text(
        editing ? 'Planned expense' : 'Add a planned expense',
        style: Theme.of(context).textTheme.titleMedium,
      ),
      const SizedBox(height: 12),
      TextField(
        controller: _name,
        autofocus: !editing,
        textCapitalization: TextCapitalization.sentences,
        decoration: const InputDecoration(labelText: 'What for'),
      ),
      const SizedBox(height: 12),
      AmountField(
        controller: _amount,
        decimals: currencyExponent(_currency),
        onChanged: (_) => setState(() => _amountError = null),
        decoration: InputDecoration(
          labelText: 'Amount ($_currency)',
          errorText: _amountError,
        ),
      ),
      if (_error != null)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(
            _error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ),
      const SizedBox(height: 16),
      FilledButton(onPressed: _busy ? null : _save, child: const Text('Save')),
      if (editing)
        TextButton(
          onPressed: _busy ? null : _delete,
          child: const Text('Delete'),
        ),
    ]);
  }
}

Future<void> showFiguresSheet(BuildContext context, PlanMonthView view) =>
    showModalBottomSheet<bool>(
      useRootNavigator: true,
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => FiguresSheet(view: view),
    );

Future<void> showItemSheet(
  BuildContext context,
  PlanMonthView view, {
  PlannedItem? item,
}) => showModalBottomSheet<bool>(
  useRootNavigator: true,
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (_) => ItemSheet(view: view, item: item),
);
