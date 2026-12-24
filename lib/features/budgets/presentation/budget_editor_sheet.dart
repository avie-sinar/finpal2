import 'package:finance_planner/core/money/money.dart';
import 'package:finance_planner/core/money/money_input.dart';
import 'package:finance_planner/core/widgets/category_icons.dart';
import 'package:finance_planner/features/budgets/data/budget_repository.dart';
import 'package:finance_planner/features/categories/data/category_repository.dart';
import 'package:finance_planner/features/categories/domain/category.dart';
import 'package:finance_planner/features/commitments/presentation/commitment_format.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Adds or changes one category's limit.
///
/// Pass [categoryId] to change an existing line; leave it null to add one.
/// The limit applies to every month or to [view]'s month only.
class BudgetEditorSheet extends ConsumerStatefulWidget {
  const BudgetEditorSheet({required this.view, this.categoryId, super.key});

  final BudgetMonthView view;
  final String? categoryId;

  @override
  ConsumerState<BudgetEditorSheet> createState() => _BudgetEditorSheetState();
}

class _BudgetEditorSheetState extends ConsumerState<BudgetEditorSheet> {
  late final TextEditingController _amount;
  String? _categoryId;
  late bool _thisMonthOnly;
  bool _busy = false;
  String? _error;
  String? _categoryError;
  String? _amountError;

  BudgetMonthView get _view => widget.view;
  bool get _hasOverride => _view.overrides.containsKey(widget.categoryId);
  bool get _hasRecurring => _view.recurring.containsKey(widget.categoryId);

  @override
  void initState() {
    super.initState();
    _categoryId = widget.categoryId;
    final current = _hasOverride
        ? _view.overrides[widget.categoryId]
        : _view.recurring[widget.categoryId];
    _amount = TextEditingController(
      text: current == null
          ? ''
          : Money(current, currencyCode: _view.currencyCode).toDecimalString(),
    );
    _thisMonthOnly = _hasOverride;
  }

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final id = _categoryId;
    final minor = parseMinorUnits(_amount.text, _view.currencyCode);
    if (id == null || minor == null) {
      setState(() {
        _categoryError = id == null ? 'Choose a category' : null;
        _amountError = minor == null
            ? 'Enter an amount, for example 500.00'
            : null;
      });
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _categoryError = null;
      _amountError = null;
    });
    final repo = ref.read(budgetRepositoryProvider);
    final result = await repo.setLimit(
      categoryId: id,
      limitMinor: minor,
      month: _thisMonthOnly ? _view.month : null,
    );
    // Changing the usual limit also clears this month's own limit, so what
    // the screen shows afterwards is what was just entered.
    if (result.isOk && !_thisMonthOnly && _view.overrides.containsKey(id)) {
      await repo.removeLimit(categoryId: id, month: _view.month);
    }
    if (!mounted) return;
    final text = failureText(result);
    if (text != null) {
      setState(() {
        _busy = false;
        final lower = text.toLowerCase();
        if (lower.contains('limit')) {
          _amountError = text;
        } else if (lower.contains('categor')) {
          _categoryError = text;
        } else {
          _error = text;
        }
      });
      return;
    }
    Navigator.of(context).pop(true);
  }

  Future<void> _remove() async {
    final id = widget.categoryId!;
    setState(() => _busy = true);
    await ref
        .read(budgetRepositoryProvider)
        .removeLimit(categoryId: id, month: _hasOverride ? _view.month : null);
    if (mounted) Navigator.of(context).pop(true);
  }

  String get _removeLabel {
    if (_hasOverride && _hasRecurring) return 'Use the usual limit';
    return 'Remove budget';
  }

  @override
  Widget build(BuildContext context) {
    final categories =
        ref.watch(categoriesProvider).asData?.value ??
        const <FinanceCategory>[];
    final taken = {..._view.recurring.keys, ..._view.overrides.keys};
    final choices = [
      for (final c in categories)
        if (c.kind != CategoryKind.income && !taken.contains(c.id)) c,
    ];
    final editing = widget.categoryId != null;
    final label = _view.labels[widget.categoryId]?.name;
    return SafeArea(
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
            children: [
              Text(
                editing ? (label ?? 'Budget') : 'Add a budget',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 12),
              if (!editing)
                DropdownButtonFormField<String>(
                  initialValue: _categoryId,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: 'Category',
                    errorText: _categoryError,
                  ),
                  items: [
                    for (final c in choices)
                      DropdownMenuItem(
                        value: c.id,
                        child: Row(
                          children: [
                            CategoryAvatar(
                              colorValue: c.colorValue,
                              iconKey: c.iconKey,
                              size: 24,
                            ),
                            const SizedBox(width: 8),
                            Flexible(
                              child: Text(
                                c.name,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                  onChanged: (value) => setState(() {
                    _categoryId = value;
                    _categoryError = null;
                  }),
                ),
              if (!editing) const SizedBox(height: 12),
              TextField(
                controller: _amount,
                autofocus: editing,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                onChanged: (_) => setState(() => _amountError = null),
                decoration: InputDecoration(
                  errorText: _amountError,
                  labelText: 'Limit (${_view.currencyCode})',
                ),
              ),
              const SizedBox(height: 12),
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: false, label: Text('Every month')),
                  ButtonSegment(value: true, label: Text('This month only')),
                ],
                selected: {_thisMonthOnly},
                onSelectionChanged: (s) =>
                    setState(() => _thisMonthOnly = s.first),
              ),
              if (_hasOverride && !_thisMonthOnly)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    'This month has its own limit; saving replaces it.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    _error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: _busy ? null : _save,
                child: const Text('Save'),
              ),
              if (editing)
                TextButton(
                  onPressed: _busy ? null : _remove,
                  child: Text(_removeLabel),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

Future<void> showBudgetEditor(
  BuildContext context,
  BudgetMonthView view, {
  String? categoryId,
}) => showModalBottomSheet<bool>(
  useRootNavigator: true,
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (_) => BudgetEditorSheet(view: view, categoryId: categoryId),
);
