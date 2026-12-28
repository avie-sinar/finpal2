import 'package:finance_planner/app/router/app_router.dart';
import 'package:finance_planner/core/dates/local_date.dart';
import 'package:finance_planner/core/money/money.dart';
import 'package:finance_planner/core/money/money_input.dart';
import 'package:finance_planner/core/widgets/amount_field.dart';
import 'package:finance_planner/core/widgets/category_icons.dart';
import 'package:finance_planner/core/widgets/colour_picker.dart';
import 'package:finance_planner/core/widgets/currency_field.dart';
import 'package:finance_planner/core/widgets/date_field.dart';
import 'package:finance_planner/core/widgets/feedback.dart';
import 'package:finance_planner/core/widgets/field_errors.dart';
import 'package:finance_planner/core/widgets/list_widgets.dart';
import 'package:finance_planner/core/widgets/picker_field.dart';
import 'package:finance_planner/features/calculators/presentation/calculator_widgets.dart';
import 'package:finance_planner/features/savings/data/savings_repository.dart';
import 'package:finance_planner/features/savings/domain/savings_models.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// Makes a goal, or changes one ([goalId]). [prefill] fills a new goal, for
/// "Save as goal" in the calculator.
class GoalEditorScreen extends ConsumerStatefulWidget {
  const GoalEditorScreen({this.goalId, this.prefill, super.key});

  final String? goalId;
  final GoalInput? prefill;

  @override
  ConsumerState<GoalEditorScreen> createState() => _GoalEditorScreenState();
}

class _GoalEditorScreenState extends ConsumerState<GoalEditorScreen> {
  final _name = TextEditingController();
  final _target = TextEditingController();
  final _start = TextEditingController();
  final _rate = TextEditingController();
  final _note = TextEditingController();
  final _errors = FieldErrors();
  String? _currency;
  DateTime? _date;
  String _iconKey = 'savings';
  int? _colorValue;
  bool _loaded = false;
  bool _saving = false;

  bool get _editing => widget.goalId != null;

  @override
  void initState() {
    super.initState();
    final prefill = widget.prefill;
    if (prefill != null) {
      _fill(prefill);
      _loaded = true;
    } else if (!_editing) {
      _loaded = true;
    } else {
      _loadExisting();
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _target.dispose();
    _start.dispose();
    _rate.dispose();
    _note.dispose();
    super.dispose();
  }

  void _fill(GoalInput input) {
    String amount(int minor) => minor == 0
        ? ''
        : Money(minor, currencyCode: input.currencyCode).toDecimalString();
    _name.text = input.name;
    _target.text = input.targetMinor > 0 ? amount(input.targetMinor) : '';
    _start.text = amount(input.startMinor);
    _rate.text = input.returnPct == 0 ? '' : '${input.returnPct}';
    _note.text = input.note ?? '';
    _currency = input.currencyCode;
    _date = input.targetDate;
    _iconKey = input.iconKey;
    _colorValue = input.colorValue;
  }

  Future<void> _loadExisting() async {
    final goal = await ref
        .read(savingsRepositoryProvider)
        .getGoal(widget.goalId!);
    if (!mounted) return;
    if (goal == null) {
      context.pop();
      return;
    }
    setState(() {
      _fill(
        GoalInput(
          name: goal.name,
          targetMinor: goal.targetMinor,
          currencyCode: goal.currencyCode,
          targetDate: goal.targetDate,
          startMinor: goal.startMinor,
          returnPct: goal.returnPct,
          iconKey: goal.iconKey,
          colorValue: goal.colorValue,
          note: goal.note,
        ),
      );
      _loaded = true;
    });
  }

  Future<void> _pickDate() async {
    final today = dateOnly(DateTime.now());
    final picked = await showDatePicker(
      context: context,
      initialDate: _date ?? today.add(const Duration(days: 365)),
      firstDate: today,
      lastDate: DateTime(today.year + 60),
    );
    if (picked != null) setState(() => _date = dateOnly(picked));
  }

  Future<void> _pickColour() async {
    final picked = await showColourPicker(
      context,
      initial: _colorValue ?? Theme.of(context).colorScheme.primary.toARGB32(),
      title: 'Goal colour',
    );
    if (picked != null) setState(() => _colorValue = picked);
  }

  Future<void> _save(String currency) async {
    _errors.clear();
    final name = _name.text.trim();
    final target = parseMinorUnits(_target.text, currency);
    final startText = _start.text.trim();
    final start = startText.isEmpty ? 0 : parseMinorUnits(startText, currency);
    final rateText = _rate.text.trim();
    final rate = rateText.isEmpty ? 0.0 : parseNumber(rateText);
    if (name.isEmpty) _errors['name'] = 'Give the goal a name';
    if (target == null || target <= 0) {
      _errors['target'] = 'Enter the amount you are saving for';
    }
    if (start == null) _errors['start'] = 'Enter an amount, or leave it empty';
    if (rate == null || rate < 0 || rate > 100) {
      _errors['rate'] = 'Enter a rate between 0 and 100';
    }
    if (_errors.isNotEmpty || target == null || start == null || rate == null) {
      setState(() {});
      _errors.scrollToFirst(['name', 'target', 'start', 'rate']);
      return;
    }
    setState(() => _saving = true);
    final input = GoalInput(
      name: name,
      targetMinor: target,
      currencyCode: currency,
      targetDate: _date,
      startMinor: start,
      returnPct: rate,
      iconKey: _iconKey,
      colorValue: _colorValue,
      note: _note.text,
    );
    final repo = ref.read(savingsRepositoryProvider);
    final goalId = widget.goalId;
    final id = goalId == null
        ? (await repo.createGoal(
            input,
          )).when<String?>(ok: (v) => v, err: (f) => null)
        : (await repo.updateGoal(
            goalId,
            input,
          )).when<String?>(ok: (_) => goalId, err: (f) => null);
    if (!mounted) return;
    if (id == null) {
      setState(() => _saving = false);
      showMessage(
        context,
        'The goal could not be saved.',
        kind: MessageKind.error,
      );
      return;
    }
    if (_editing) {
      showMessage(context, 'Goal saved.', kind: MessageKind.success);
      context.pop();
    } else {
      showMessage(context, 'Goal created.', kind: MessageKind.success);
      context.pushReplacement(AppRoutes.savingsGoal(id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final defaultCurrency = calculatorCurrency(ref);
    final currency = _currency ?? defaultCurrency;
    return Scaffold(
      appBar: AppBar(title: Text(_editing ? 'Edit goal' : 'New goal')),
      body: !_loaded
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
              children: [
                KeyedSubtree(
                  key: _errors.keyFor('name'),
                  child: TextField(
                    controller: _name,
                    maxLength: 60,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: InputDecoration(
                      labelText: 'Name',
                      hintText: 'Holiday, deposit, emergency fund',
                      errorText: _errors['name'],
                    ),
                    onChanged: (_) => setState(() => _errors.remove('name')),
                  ),
                ),
                const SizedBox(height: 12),
                if (_editing)
                  InputDecorator(
                    decoration: const InputDecoration(
                      labelText: 'Currency',
                      helperText: 'The currency of a goal cannot be changed',
                    ),
                    child: Text(currency),
                  )
                else
                  CurrencyField(
                    value: currency,
                    onChanged: (value) => setState(() => _currency = value),
                  ),
                const SizedBox(height: 12),
                KeyedSubtree(
                  key: _errors.keyFor('target'),
                  child: AmountField(
                    controller: _target,
                    decimals: currencyExponent(currency),
                    decoration: InputDecoration(
                      labelText: 'Goal ($currency)',
                      errorText: _errors['target'],
                    ),
                    onChanged: (_) => setState(() => _errors.remove('target')),
                  ),
                ),
                const SizedBox(height: 12),
                DateField(
                  label: 'Target date (optional)',
                  value: _date,
                  placeholder: 'No date',
                  onTap: _pickDate,
                  onClear: () => setState(() => _date = null),
                ),
                const SizedBox(height: 12),
                KeyedSubtree(
                  key: _errors.keyFor('start'),
                  child: AmountField(
                    controller: _start,
                    decimals: currencyExponent(currency),
                    decoration: InputDecoration(
                      labelText: 'Saved already, optional ($currency)',
                      errorText: _errors['start'],
                    ),
                    onChanged: (_) => setState(() => _errors.remove('start')),
                  ),
                ),
                const SizedBox(height: 12),
                KeyedSubtree(
                  key: _errors.keyFor('rate'),
                  child: AmountField(
                    controller: _rate,
                    decimals: 2,
                    trimZeros: true,
                    decoration: InputDecoration(
                      labelText: 'Interest or return, optional (% a year)',
                      helperText: 'Used to work out the monthly amount needed',
                      errorText: _errors['rate'],
                    ),
                    onChanged: (_) => setState(() => _errors.remove('rate')),
                  ),
                ),
                const SizedBox(height: 12),
                PickerField<String>(
                  label: 'Icon',
                  value: _iconKey,
                  searchable: true,
                  options: [
                    for (final entry in categoryIconOptions.entries)
                      PickerOption<String>(
                        value: entry.key,
                        label: iconLabelForKey(entry.key),
                        icon: entry.value,
                      ),
                  ],
                  onChanged: (value) =>
                      setState(() => _iconKey = value ?? 'savings'),
                ),
                const SizedBox(height: 12),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: CategoryTile(
                    colorValue:
                        _colorValue ??
                        Theme.of(context).colorScheme.primary.toARGB32(),
                    iconKey: _iconKey,
                  ),
                  title: const Text('Colour'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: _pickColour,
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _note,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: 'Note (optional)',
                  ),
                ),
                const SizedBox(height: 24),
                FilledButton(
                  onPressed: _saving ? null : () => _save(currency),
                  child: Text(_editing ? 'Save changes' : 'Create goal'),
                ),
              ],
            ),
    );
  }
}
