import 'package:finance_planner/core/dates/local_date.dart';
import 'package:finance_planner/core/money/money.dart';
import 'package:finance_planner/core/widgets/amount_field.dart';
import 'package:finance_planner/core/widgets/picker_field.dart';
import 'package:finance_planner/features/calculators/presentation/calculator_widgets.dart';
import 'package:finance_planner/features/simulator/domain/simulator_models.dart';
import 'package:material_ui/material_ui.dart';

/// The calendar month a simulated month stands for (1 is next month).
DateTime simMonthDate(int month, {DateTime? today}) {
  final now = today ?? DateTime.now();
  return DateTime(now.year, now.month + month);
}

/// A one-line description of a change, for the list.
String leverSummary(Lever lever, String currency, {DateTime? today}) {
  String when(int m) => formatMonthYear(simMonthDate(m, today: today));
  String pct(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);
  switch (lever.kind) {
    case LeverKind.spendingCut:
      return '${pct(lever.percent)}% less on ${lever.categoryName}, '
          'from ${when(lever.fromMonth)}';
    case LeverKind.incomeChange:
      final sign = lever.percent >= 0 ? '+' : '-';
      return 'Income $sign${pct(lever.percent.abs())}%, '
          'from ${when(lever.fromMonth)}';
    case LeverKind.oneOff:
      final sign = lever.amountMinor >= 0 ? '+' : '-';
      final money = formatMoney(lever.amountMinor.abs(), currency);
      final name = lever.label.isEmpty ? 'One-off' : lever.label;
      return '$name: $sign$money in ${when(lever.fromMonth)}';
    case LeverKind.recurring:
      final name = lever.label.isEmpty ? 'New cost' : lever.label;
      final end = lever.toMonth == null ? '' : ' to ${when(lever.toMonth!)}';
      return '$name: ${formatMoney(lever.amountMinor, currency)} a month, '
          'from ${when(lever.fromMonth)}$end';
    case LeverKind.pauseCommitment:
      final end = lever.toMonth == null ? '' : ' to ${when(lever.toMonth!)}';
      return 'Pause ${lever.label} (saves '
          '${formatMoney(lever.amountMinor, currency)} a month), '
          'from ${when(lever.fromMonth)}$end';
    case LeverKind.goalSaving:
      final end = lever.toMonth == null ? '' : ' to ${when(lever.toMonth!)}';
      return 'Put ${formatMoney(lever.amountMinor, currency)} a month into '
          '${lever.label}, from ${when(lever.fromMonth)}$end';
  }
}

/// Opens the sheet that makes one change; null when it is closed.
Future<Lever?> showLeverSheet(
  BuildContext context, {
  required SimBaseline baseline,
  required int months,
  required String id,
}) => showModalBottomSheet<Lever>(
  context: context,
  useRootNavigator: true,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (_) => LeverSheet(baseline: baseline, months: months, id: id),
);

class LeverSheet extends StatefulWidget {
  const LeverSheet({
    required this.baseline,
    required this.months,
    required this.id,
    super.key,
  });

  final SimBaseline baseline;
  final int months;
  final String id;

  @override
  State<LeverSheet> createState() => _LeverSheetState();
}

class _LeverSheetState extends State<LeverSheet> {
  final _percent = TextEditingController();
  final _amount = TextEditingController();
  final _label = TextEditingController();
  LeverKind _kind = LeverKind.spendingCut;
  String _categoryKey = allSpendingKey;
  bool _windfall = false;
  bool _drop = false;
  int _from = 1;
  int? _to;
  String _refId = '';
  String? _error;

  @override
  void dispose() {
    _percent.dispose();
    _amount.dispose();
    _label.dispose();
    super.dispose();
  }

  String get _currency => widget.baseline.currencyCode;

  String _categoryName() {
    if (_categoryKey == allSpendingKey) return 'All spending';
    for (final c in widget.baseline.categories) {
      if (c.key == _categoryKey) return c.name;
    }
    return 'All spending';
  }

  void _save() {
    final percent = parseNumber(_percent.text);
    final minor = parseAmount(_amount.text, _currency);
    switch (_kind) {
      case LeverKind.spendingCut:
        if (percent == null || percent <= 0 || percent > 100) {
          return _fail('Enter a percentage between 0 and 100');
        }
      case LeverKind.incomeChange:
        if (percent == null || percent <= 0 || percent > 100) {
          return _fail('Enter a percentage between 0 and 100');
        }
      case LeverKind.oneOff:
      case LeverKind.recurring:
        if (minor == null || minor <= 0) {
          return _fail('Enter an amount above zero');
        }
      case LeverKind.pauseCommitment:
        if (_commitment() == null) return _fail('Choose a commitment');
      case LeverKind.goalSaving:
        if (_goal() == null) return _fail('Choose a goal');
        if (minor == null || minor <= 0) {
          return _fail('Enter an amount above zero');
        }
    }
    final to = _hasEnd ? _to : null;
    if (to != null && to < _from) {
      return _fail('The end cannot be before the start');
    }
    Navigator.of(context).pop(
      Lever(
        id: widget.id,
        kind: _kind,
        refId: _kind == LeverKind.pauseCommitment
            ? _commitment()!.id
            : _kind == LeverKind.goalSaving
            ? _goal()!.id
            : '',
        label: switch (_kind) {
          LeverKind.pauseCommitment => _commitment()!.name,
          LeverKind.goalSaving => _goal()!.name,
          _ => _label.text.trim(),
        },
        categoryKey: _categoryKey,
        categoryName: _categoryName(),
        percent: switch (_kind) {
          LeverKind.spendingCut => percent ?? 0,
          LeverKind.incomeChange => (_drop ? -1 : 1) * (percent ?? 0),
          _ => 0,
        },
        amountMinor: switch (_kind) {
          LeverKind.oneOff => (_windfall ? 1 : -1) * (minor ?? 0),
          LeverKind.recurring || LeverKind.goalSaving => minor ?? 0,
          LeverKind.pauseCommitment => _commitment()!.monthlyMinor,
          _ => 0,
        },
        fromMonth: _from,
        toMonth: to,
      ),
    );
  }

  bool get _hasEnd =>
      _kind == LeverKind.recurring ||
      _kind == LeverKind.pauseCommitment ||
      _kind == LeverKind.goalSaving;

  SimCommitment? _commitment() {
    for (final c in widget.baseline.commitments) {
      if (c.id == _refId) return c;
    }
    return null;
  }

  SimGoal? _goal() {
    for (final g in widget.baseline.goals) {
      if (g.id == _refId) return g;
    }
    return null;
  }

  void _fail(String message) => setState(() => _error = message);

  List<PickerOption<int>> _monthOptions() => [
    for (var m = 1; m <= widget.months; m++)
      PickerOption(
        value: m,
        label: formatMonthYear(simMonthDate(m)),
        icon: Icons.event_outlined,
      ),
  ];

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final percentLabel = _kind == LeverKind.incomeChange
        ? 'Change in income (%)'
        : 'Spend less by (%)';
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
            Text('Add a change', style: text.titleLarge),
            const SizedBox(height: 16),
            PickerField<LeverKind>(
              label: 'What changes',
              value: _kind,
              options: [
                const PickerOption(
                  value: LeverKind.spendingCut,
                  label: 'Spend less',
                  icon: Icons.trending_down,
                ),
                const PickerOption(
                  value: LeverKind.incomeChange,
                  label: 'Income changes',
                  icon: Icons.work_outline,
                ),
                const PickerOption(
                  value: LeverKind.oneOff,
                  label: 'One-off amount',
                  icon: Icons.bolt_outlined,
                ),
                const PickerOption(
                  value: LeverKind.recurring,
                  label: 'New monthly cost',
                  icon: Icons.repeat,
                ),
                if (widget.baseline.commitments.isNotEmpty)
                  const PickerOption(
                    value: LeverKind.pauseCommitment,
                    label: 'Pause a commitment',
                    icon: Icons.pause_circle_outline,
                  ),
                if (widget.baseline.goals.isNotEmpty)
                  const PickerOption(
                    value: LeverKind.goalSaving,
                    label: 'Save more for a goal',
                    icon: Icons.flag_outlined,
                  ),
              ],
              onChanged: (value) => setState(() {
                _kind = value ?? LeverKind.spendingCut;
                _refId = '';
                _error = null;
              }),
            ),
            const SizedBox(height: 12),
            if (_kind == LeverKind.spendingCut) ...[
              PickerField<String>(
                label: 'Category',
                value: _categoryKey,
                searchable: true,
                options: [
                  const PickerOption(
                    value: allSpendingKey,
                    label: 'All spending',
                    icon: Icons.all_inclusive,
                  ),
                  for (final c in widget.baseline.categories)
                    PickerOption(
                      value: c.key,
                      label: c.name,
                      icon: Icons.category_outlined,
                    ),
                ],
                onChanged: (value) =>
                    setState(() => _categoryKey = value ?? allSpendingKey),
              ),
              const SizedBox(height: 12),
            ],
            if (_kind == LeverKind.incomeChange) ...[
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: false, label: Text('Raise')),
                  ButtonSegment(value: true, label: Text('Drop')),
                ],
                selected: {_drop},
                showSelectedIcon: false,
                onSelectionChanged: (s) => setState(() => _drop = s.first),
              ),
              const SizedBox(height: 12),
            ],
            if (_kind == LeverKind.spendingCut ||
                _kind == LeverKind.incomeChange)
              AmountField(
                controller: _percent,
                decimals: 2,
                trimZeros: true,
                decoration: InputDecoration(
                  labelText: percentLabel,
                  errorText: _error,
                ),
                onChanged: (_) => setState(() => _error = null),
              ),
            if (_kind == LeverKind.oneOff) ...[
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: false, label: Text('Money out')),
                  ButtonSegment(value: true, label: Text('Money in')),
                ],
                selected: {_windfall},
                showSelectedIcon: false,
                onSelectionChanged: (s) => setState(() => _windfall = s.first),
              ),
              const SizedBox(height: 12),
            ],
            if (_kind == LeverKind.pauseCommitment) ...[
              PickerField<String>(
                label: 'Commitment',
                value: _refId.isEmpty ? null : _refId,
                searchable: true,
                errorText: _error,
                options: [
                  for (final c in widget.baseline.commitments)
                    PickerOption(
                      value: c.id,
                      label: c.name,
                      icon: Icons.event_repeat_outlined,
                    ),
                ],
                onChanged: (value) => setState(() {
                  _refId = value ?? '';
                  _error = null;
                }),
              ),
              if (_commitment() != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    'Costs about '
                    '${formatMoney(_commitment()!.monthlyMinor, _currency)} '
                    'in an average month.',
                    style: text.bodySmall,
                  ),
                ),
            ],
            if (_kind == LeverKind.goalSaving) ...[
              PickerField<String>(
                label: 'Goal',
                value: _refId.isEmpty ? null : _refId,
                options: [
                  for (final g in widget.baseline.goals)
                    PickerOption(
                      value: g.id,
                      label: g.name,
                      icon: Icons.flag_outlined,
                    ),
                ],
                onChanged: (value) => setState(() {
                  _refId = value ?? '';
                  _error = null;
                }),
              ),
              const SizedBox(height: 12),
              AmountField(
                controller: _amount,
                decimals: currencyExponent(_currency),
                decoration: InputDecoration(
                  labelText: 'Extra a month ($_currency)',
                  errorText: _error,
                ),
                onChanged: (_) => setState(() => _error = null),
              ),
            ],
            if (_kind == LeverKind.oneOff || _kind == LeverKind.recurring) ...[
              TextField(
                controller: _label,
                maxLength: 40,
                decoration: const InputDecoration(
                  labelText: 'Name (optional)',
                  counterText: '',
                ),
              ),
              const SizedBox(height: 12),
              AmountField(
                controller: _amount,
                decimals: currencyExponent(_currency),
                decoration: InputDecoration(
                  labelText: _kind == LeverKind.recurring
                      ? 'Amount a month ($_currency)'
                      : 'Amount ($_currency)',
                  errorText: _error,
                ),
                onChanged: (_) => setState(() => _error = null),
              ),
            ],
            const SizedBox(height: 12),
            PickerField<int>(
              label: _kind == LeverKind.oneOff ? 'Month' : 'From',
              value: _from,
              options: _monthOptions(),
              onChanged: (value) => setState(() => _from = value ?? 1),
            ),
            if (_hasEnd) ...[
              const SizedBox(height: 12),
              PickerField<int>(
                label: 'Until',
                value: _to,
                placeholder: 'No end',
                emptyLabel: 'No end',
                options: _monthOptions(),
                onChanged: (value) => setState(() => _to = value),
              ),
            ],
            const SizedBox(height: 16),
            FilledButton(onPressed: _save, child: const Text('Add')),
          ],
        ),
      ),
    );
  }
}
