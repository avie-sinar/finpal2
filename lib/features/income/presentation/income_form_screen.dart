import 'package:finance_planner/core/dates/local_date.dart';
import 'package:finance_planner/core/money/money.dart';
import 'package:finance_planner/core/widgets/field_errors.dart';
import 'package:finance_planner/core/widgets/form_section.dart';
import 'package:finance_planner/features/accounts/data/account_repository.dart';
import 'package:finance_planner/features/accounts/domain/finance_account.dart';
import 'package:finance_planner/features/categories/data/category_repository.dart';
import 'package:finance_planner/features/categories/domain/category.dart';
import 'package:finance_planner/features/commitments/domain/recurrence.dart';
import 'package:finance_planner/features/commitments/presentation/commitment_format.dart';
import 'package:finance_planner/features/foundation/data/profile_repository.dart';
import 'package:finance_planner/features/income/data/income_repository.dart';
import 'package:finance_planner/features/income/domain/income_models.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// How often an income repeats. Custom rules are left to commitments.
const List<CommitmentFrequency> _frequencies = [
  CommitmentFrequency.weekly,
  CommitmentFrequency.biweekly,
  CommitmentFrequency.monthly,
  CommitmentFrequency.quarterly,
  CommitmentFrequency.halfYearly,
  CommitmentFrequency.yearly,
  CommitmentFrequency.oneTime,
];

/// Adds a recurring income, or edits the one with [incomeId].
class IncomeFormScreen extends ConsumerStatefulWidget {
  const IncomeFormScreen({this.incomeId, super.key});

  final String? incomeId;

  @override
  ConsumerState<IncomeFormScreen> createState() => _IncomeFormScreenState();
}

class _IncomeFormScreenState extends ConsumerState<IncomeFormScreen> {
  final _name = TextEditingController();
  final _amount = TextEditingController();
  final _note = TextEditingController();

  CommitmentFrequency _frequency = CommitmentFrequency.monthly;
  DateTime _start = dateOnly(DateTime.now());
  DateTime? _endDate;
  bool _hasEnd = false;
  String? _accountId;
  String? _categoryId;
  bool _isSalary = false;

  bool _loading = false;
  bool _notFound = false;
  bool _busy = false;
  String? _error;
  final _fieldErrors = FieldErrors();

  static const _fieldOrder = ['name', 'amount', 'endDate', 'account'];

  bool get _editing => widget.incomeId != null;

  @override
  void initState() {
    super.initState();
    if (_editing) {
      _loading = true;
      _load();
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final detail = await ref
        .read(incomeRepositoryProvider)
        .getDetail(widget.incomeId!);
    if (!mounted) return;
    if (detail == null) {
      setState(() {
        _loading = false;
        _notFound = true;
      });
      return;
    }
    final i = detail.item;
    setState(() {
      _name.text = i.name;
      _amount.text = Money(
        i.expectedAmountMinor,
        currencyCode: i.currencyCode,
      ).toDecimalString();
      _note.text = i.note ?? '';
      _frequency = _frequencies.contains(i.frequency)
          ? i.frequency
          : CommitmentFrequency.monthly;
      _start = i.startDate;
      _endDate = i.endDate;
      _hasEnd = i.endDate != null;
      _accountId = i.accountId;
      _categoryId = i.categoryId;
      _isSalary = i.isSalary;
      _loading = false;
    });
  }

  Future<DateTime?> _pickDate(DateTime initial) {
    final now = DateTime.now();
    return showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2000),
      lastDate: DateTime(now.year + 20, 12, 31),
    );
  }

  IncomeInput? _buildInput(String currency) {
    _fieldErrors.clear();
    final name = _name.text.trim();
    if (name.isEmpty) _fieldErrors['name'] = 'Enter a name';
    Money? amount;
    try {
      amount = Money.parse(_amount.text, currencyCode: currency);
      if (amount.minorUnits <= 0) {
        _fieldErrors['amount'] = 'Enter an amount above zero';
      }
    } on FormatException {
      _fieldErrors['amount'] = 'Enter the amount as a number, like 5000.00';
    }
    final accountId = _accountId;
    if (accountId == null) {
      _fieldErrors['account'] = 'Choose the account the money goes into';
    }
    final oneTime = _frequency == CommitmentFrequency.oneTime;
    DateTime? until;
    if (!oneTime && _hasEnd) {
      until = _endDate;
      if (until == null) {
        _fieldErrors['endDate'] = 'Choose the end date';
      } else if (until.isBefore(_start)) {
        _fieldErrors['endDate'] =
            'The end date cannot be before the start date';
      }
    }
    if (_fieldErrors.isNotEmpty || amount == null || accountId == null) {
      _fieldErrors.scrollToFirst(_fieldOrder);
      return null;
    }
    return IncomeInput(
      name: name,
      expectedAmountMinor: amount.minorUnits,
      frequency: _frequency,
      rule: RecurrenceRule.forFrequency(_frequency, until: until),
      startDate: _start,
      endDate: until,
      accountId: accountId,
      categoryId: _categoryId,
      note: _note.text,
      isSalary: _isSalary,
    );
  }

  Future<void> _save(String currency) async {
    if (_busy) return;
    _error = null;
    final input = _buildInput(currency);
    if (input == null) {
      setState(() {});
      return;
    }
    setState(() => _busy = true);
    final repository = ref.read(incomeRepositoryProvider);
    final today = dateOnly(DateTime.now());
    final String? message;
    if (_editing) {
      message = failureText(
        await repository.update(widget.incomeId!, input, today: today),
      );
    } else {
      message = failureText(await repository.create(input, today: today));
    }
    if (!mounted) return;
    final problem = message;
    if (problem == null) {
      context.pop();
    } else {
      setState(() => _showFailure(problem));
    }
  }

  void _showFailure(String message) {
    _busy = false;
    final lower = message.toLowerCase();
    String? field;
    if (lower.contains('end date') || lower.contains('until date')) {
      field = 'endDate';
    } else if (lower.contains('amount')) {
      field = 'amount';
    } else if (lower.contains('name')) {
      field = 'name';
    } else if (lower.contains('category')) {
      field = 'category';
    } else if (lower.contains('account')) {
      field = 'account';
    }
    if (field == null) {
      _error = message;
    } else {
      _fieldErrors[field] = message;
      _fieldErrors.scrollToFirst([field]);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return Scaffold(
        appBar: AppBar(),
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    if (_notFound) {
      return Scaffold(
        appBar: AppBar(),
        body: const Center(
          child: Text('This recurring income no longer exists.'),
        ),
      );
    }
    final scheme = Theme.of(context).colorScheme;
    final base =
        ref.watch(defaultCurrencyProvider).value ?? fallbackDefaultCurrency;
    final allAccounts =
        ref.watch(accountsWithBalancesProvider).value ??
        const <AccountBalance>[];
    final categories =
        ref.watch(categoriesProvider).value ?? const <FinanceCategory>[];
    final accounts = [
      for (final item in allAccounts)
        if (!item.account.isArchived || item.account.id == _accountId)
          item.account,
    ];
    // New incomes start with the first account so the form can be saved.
    final accountId = accounts.any((a) => a.id == _accountId)
        ? _accountId
        : (accounts.isEmpty ? null : accounts.first.id);
    if (accountId != _accountId) _accountId = accountId;
    FinanceAccount? account;
    for (final candidate in accounts) {
      if (candidate.id == accountId) account = candidate;
    }
    final currency = account?.currencyCode ?? base;
    final categoryOptions = [
      for (final category in categories)
        if (category.kind == CategoryKind.income) category,
    ];
    final validCategory = categoryOptions.any((c) => c.id == _categoryId)
        ? _categoryId
        : null;
    final oneTime = _frequency == CommitmentFrequency.oneTime;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          _editing ? 'Edit recurring income' : 'Add recurring income',
        ),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_editing)
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Text(
                  'Changes apply to dates that are not received or skipped. '
                  'Received dates stay as they are.',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ),
            FormSection(
              icon: Icons.badge_outlined,
              color: const Color(0xFF22C55E),
              title: 'Basics',
              children: [
                TextField(
                  key: _fieldErrors.keyFor('name'),
                  controller: _name,
                  textCapitalization: TextCapitalization.words,
                  maxLength: 120,
                  onChanged: (_) => setState(() => _fieldErrors.remove('name')),
                  decoration: InputDecoration(
                    labelText: 'Name',
                    hintText: 'Salary, Rental, Dividends',
                    counterText: '',
                    errorText: _fieldErrors['name'],
                  ),
                ),
                const SizedBox(height: 16),
                TextField(
                  key: _fieldErrors.keyFor('amount'),
                  controller: _amount,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  onChanged: (_) =>
                      setState(() => _fieldErrors.remove('amount')),
                  decoration: InputDecoration(
                    labelText: 'Amount each time ($currency)',
                    errorText: _fieldErrors['amount'],
                  ),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('This is my salary'),
                  subtitle: const Text(
                    'The Planner counts it as salary. Other income counts '
                    'as extra income.',
                  ),
                  value: _isSalary,
                  onChanged: (value) => setState(() => _isSalary = value),
                ),
              ],
            ),
            FormSection(
              icon: Icons.event_repeat,
              color: const Color(0xFFA855F7),
              title: 'Schedule',
              children: [
                DropdownButtonFormField<CommitmentFrequency>(
                  key: ValueKey('frequency-$_frequency'),
                  initialValue: _frequency,
                  decoration: const InputDecoration(labelText: 'Repeats'),
                  items: [
                    for (final f in _frequencies)
                      DropdownMenuItem(value: f, child: Text(f.label)),
                  ],
                  onChanged: (value) =>
                      setState(() => _frequency = value ?? _frequency),
                ),
                const SizedBox(height: 8),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.calendar_today_outlined),
                  title: Text(formatShortDate(_start)),
                  subtitle: Text(oneTime ? 'Expected on' : 'First expected on'),
                  onTap: () async {
                    final picked = await _pickDate(_start);
                    if (picked != null) {
                      setState(() => _start = dateOnly(picked));
                    }
                  },
                ),
                if (!oneTime) ...[
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Stops on a date'),
                    value: _hasEnd,
                    onChanged: (value) => setState(() {
                      _hasEnd = value;
                      _fieldErrors.remove('endDate');
                    }),
                  ),
                  if (_hasEnd) ...[
                    ListTile(
                      key: _fieldErrors.keyFor('endDate'),
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.event_busy_outlined),
                      title: Text(
                        _endDate == null
                            ? 'Choose a date'
                            : formatShortDate(_endDate!),
                      ),
                      subtitle: const Text('Last day it can be expected'),
                      onTap: () async {
                        final picked = await _pickDate(_endDate ?? _start);
                        if (picked != null) {
                          setState(() {
                            _endDate = dateOnly(picked);
                            _fieldErrors.remove('endDate');
                          });
                        }
                      },
                    ),
                    FieldErrorText(_fieldErrors['endDate']),
                  ],
                ],
              ],
            ),
            FormSection(
              icon: Icons.account_balance_wallet_outlined,
              color: const Color(0xFF3B82F6),
              title: 'Where it goes',
              children: [
                if (accounts.isEmpty) ...[
                  Text(
                    'Create an account first in More > Accounts.',
                    key: _fieldErrors.keyFor('account'),
                  ),
                  FieldErrorText(_fieldErrors['account']),
                ] else
                  DropdownButtonFormField<String>(
                    key: ValueKey('account-$accountId-${accounts.length}'),
                    initialValue: accountId,
                    decoration: InputDecoration(
                      labelText: 'Received into',
                      helperText: 'Sets the currency of this income.',
                      errorText: _fieldErrors['account'],
                    ),
                    items: [
                      for (final item in accounts)
                        DropdownMenuItem<String>(
                          value: item.id,
                          child: Text('${item.name} (${item.currencyCode})'),
                        ),
                    ],
                    onChanged: (value) => setState(() {
                      _accountId = value;
                      _fieldErrors.remove('account');
                    }),
                  ),
                const SizedBox(height: 16),
                DropdownButtonFormField<String?>(
                  key: ValueKey('category-$validCategory'),
                  initialValue: validCategory,
                  decoration: InputDecoration(
                    labelText: 'Category',
                    errorText: _fieldErrors['category'],
                  ),
                  items: [
                    const DropdownMenuItem<String?>(
                      value: null,
                      child: Text('No category'),
                    ),
                    for (final category in categoryOptions)
                      DropdownMenuItem<String?>(
                        value: category.id,
                        child: Text(category.name),
                      ),
                  ],
                  onChanged: (value) => setState(() {
                    _categoryId = value;
                    _fieldErrors.remove('category');
                  }),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _note,
                  textCapitalization: TextCapitalization.sentences,
                  maxLines: 3,
                  minLines: 1,
                  decoration: const InputDecoration(
                    labelText: 'Notes (optional)',
                  ),
                ),
              ],
            ),
            if (_error != null) ...[
              const SizedBox(height: 16),
              Text(_error!, style: TextStyle(color: scheme.error)),
            ],
            const SizedBox(height: 24),
            FilledButton(
              onPressed: _busy ? null : () => _save(currency),
              child: Text(_busy ? 'Saving...' : 'Save'),
            ),
          ],
        ),
      ),
    );
  }
}
