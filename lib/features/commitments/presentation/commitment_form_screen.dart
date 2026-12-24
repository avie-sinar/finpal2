import 'dart:async';

import 'package:finance_planner/core/dates/local_date.dart';
import 'package:finance_planner/core/money/money.dart';
import 'package:finance_planner/core/widgets/field_errors.dart';
import 'package:finance_planner/core/widgets/form_section.dart';
import 'package:finance_planner/features/accounts/data/account_repository.dart';
import 'package:finance_planner/features/accounts/domain/finance_account.dart';
import 'package:finance_planner/features/categories/data/category_repository.dart';
import 'package:finance_planner/features/categories/domain/category.dart';
import 'package:finance_planner/features/commitments/data/commitment_providers.dart';
import 'package:finance_planner/features/commitments/domain/commitment_models.dart';
import 'package:finance_planner/features/commitments/domain/recurrence.dart';
import 'package:finance_planner/features/commitments/presentation/commitment_format.dart';
import 'package:finance_planner/features/foundation/data/profile_repository.dart';
import 'package:finance_planner/features/reminders/data/reminder_service.dart';
import 'package:finance_planner/features/reminders/domain/reminder_models.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

const List<String> _paymentMethods = [
  'Cash',
  'Debit card',
  'Credit card',
  'Bank transfer',
  'E-wallet',
  'Other',
];

enum _EndMode { never, onDate, afterCount }

/// Adds a commitment, or edits the one with [commitmentId].
class CommitmentFormScreen extends ConsumerStatefulWidget {
  const CommitmentFormScreen({this.commitmentId, super.key});

  final String? commitmentId;

  @override
  ConsumerState<CommitmentFormScreen> createState() =>
      _CommitmentFormScreenState();
}

class _CommitmentFormScreenState extends ConsumerState<CommitmentFormScreen> {
  final _name = TextEditingController();
  final _amount = TextEditingController();
  final _provider = TextEditingController();
  final _notes = TextEditingController();
  final _interval = TextEditingController(text: '1');
  final _count = TextEditingController(text: '12');

  CommitmentFrequency _frequency = CommitmentFrequency.monthly;
  RecurrenceUnit _customUnit = RecurrenceUnit.monthly;
  DateTime _start = dateOnly(DateTime.now());
  _EndMode _endMode = _EndMode.never;
  DateTime? _endDate;
  String? _accountId;
  String? _categoryId;
  String? _paymentMethod;
  bool _remind = true;

  /// Days before the due date for this commitment; null uses the default
  /// from Settings > Reminders, 0 means no early reminder.
  int? _leadOverride;

  bool _loading = false;
  bool _notFound = false;
  bool _busy = false;
  String? _error;
  final _fieldErrors = FieldErrors();

  /// The fields that can show a message, top to bottom.
  static const _fieldOrder = ['name', 'amount', 'interval', 'endDate', 'count'];

  bool get _editing => widget.commitmentId != null;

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
    _provider.dispose();
    _notes.dispose();
    _interval.dispose();
    _count.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final detail = await ref
        .read(commitmentRepositoryProvider)
        .get(widget.commitmentId!);
    if (!mounted) return;
    if (detail == null) {
      setState(() {
        _loading = false;
        _notFound = true;
      });
      return;
    }
    final c = detail.commitment;
    setState(() {
      _name.text = c.name;
      _amount.text = Money(
        c.expectedAmountMinor,
        currencyCode: c.currencyCode,
      ).toDecimalString();
      _provider.text = c.provider ?? '';
      _notes.text = c.description ?? '';
      _frequency = c.frequency;
      if (c.rule.unit != RecurrenceUnit.oneTime) {
        _customUnit = c.rule.unit;
        _interval.text = '${c.rule.interval}';
      }
      _start = c.startDate;
      if (c.rule.untilDate != null) {
        _endMode = _EndMode.onDate;
        _endDate = parseIsoDate(c.rule.untilDate!);
      } else if (c.rule.occurrenceCount != null) {
        _endMode = _EndMode.afterCount;
        _count.text = '${c.rule.occurrenceCount}';
      }
      _accountId = c.accountId;
      _categoryId = c.categoryId;
      _paymentMethod = c.paymentMethod;
      final prefs = CommitmentReminderPrefs.fromJson(c.reminderJson);
      _remind = prefs.enabled;
      _leadOverride = prefs.leadDays;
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

  /// Reads the form; returns null after recording a message for every field
  /// that cannot be understood.
  CommitmentInput? _buildInput(String currency) {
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
      _fieldErrors['amount'] = 'Enter the amount as a number, like 150.00';
    }

    final oneTime = _frequency == CommitmentFrequency.oneTime;
    int? count;
    DateTime? until;
    if (!oneTime) {
      if (_endMode == _EndMode.afterCount) {
        count = int.tryParse(_count.text.trim());
        if (count == null || count < 1) {
          _fieldErrors['count'] = 'Enter how many payments, such as 12';
        }
      } else if (_endMode == _EndMode.onDate) {
        until = _endDate;
        if (until == null) {
          _fieldErrors['endDate'] = 'Choose the end date';
        } else if (until.isBefore(_start)) {
          _fieldErrors['endDate'] =
              'The end date cannot be before the start date';
        }
      }
    }

    int? interval;
    if (_frequency == CommitmentFrequency.custom) {
      interval = int.tryParse(_interval.text.trim());
      if (interval == null || interval < 1) {
        _fieldErrors['interval'] = 'Enter how often it repeats, such as 2';
      }
    }
    if (_fieldErrors.isNotEmpty || amount == null) {
      _fieldErrors.scrollToFirst(_fieldOrder);
      return null;
    }

    final RecurrenceRule rule;
    if (_frequency == CommitmentFrequency.custom) {
      rule = RecurrenceRule(
        unit: _customUnit,
        interval: interval!,
        occurrenceCount: count,
        untilDate: until == null ? null : formatIsoDate(until),
      );
    } else {
      rule = RecurrenceRule.forFrequency(
        _frequency,
        occurrenceCount: count,
        until: until,
      );
    }
    return CommitmentInput(
      name: name,
      expectedAmountMinor: amount.minorUnits,
      frequency: _frequency,
      rule: rule,
      startDate: _start,
      endDate: until,
      accountId: _accountId,
      categoryId: _categoryId,
      description: _notes.text,
      provider: _provider.text,
      paymentMethod: _paymentMethod,
      reminderJson: CommitmentReminderPrefs(
        enabled: _remind,
        leadDays: _leadOverride,
      ).toJson(),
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
    final repository = ref.read(commitmentRepositoryProvider);
    final today = dateOnly(DateTime.now());
    final String? message;
    if (_editing) {
      final result = await repository.update(
        widget.commitmentId!,
        input,
        today: today,
      );
      message = failureText(result);
    } else {
      final result = await repository.create(input, today: today);
      message = failureText(result);
    }
    if (!mounted) return;
    final problem = message;
    if (problem == null) {
      if (!_editing && _remind) {
        // Ask for notification permission once the first reminder exists.
        unawaited(ref.read(reminderServiceProvider).ensurePermission());
      }
      context.pop();
    } else {
      setState(() => _showFailure(problem));
    }
  }

  /// Puts a failure from saving under the field it is about, or at the
  /// bottom when it is not about one.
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
        body: const Center(child: Text('This commitment no longer exists.')),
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
    FinanceAccount? account;
    for (final candidate in accounts) {
      if (candidate.id == _accountId) account = candidate;
    }
    final currency = account?.currencyCode ?? base;

    final categoryOptions = [
      for (final kind in const [CategoryKind.commitment, CategoryKind.expense])
        for (final category in categories)
          if (category.kind == kind) category,
    ];
    final validCategory = categoryOptions.any((c) => c.id == _categoryId)
        ? _categoryId
        : null;

    final oneTime = _frequency == CommitmentFrequency.oneTime;
    return Scaffold(
      appBar: AppBar(
        title: Text(_editing ? 'Edit commitment' : 'Add commitment'),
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
                  'Changes apply to due dates from today that are not paid '
                  'yet. Past and paid due dates stay as they are.',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ),
            FormSection(
              icon: Icons.badge_outlined,
              color: const Color(0xFF3B82F6),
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
                    hintText: 'Electricity, Car loan, Netflix',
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
                    for (final f in CommitmentFrequency.values)
                      DropdownMenuItem(value: f, child: Text(f.label)),
                  ],
                  onChanged: (value) =>
                      setState(() => _frequency = value ?? _frequency),
                ),
                if (_frequency == CommitmentFrequency.custom) ...[
                  const SizedBox(height: 16),
                  Row(
                    key: _fieldErrors.keyFor('interval'),
                    children: [
                      SizedBox(
                        width: 96,
                        child: TextField(
                          controller: _interval,
                          keyboardType: TextInputType.number,
                          onChanged: (_) =>
                              setState(() => _fieldErrors.remove('interval')),
                          decoration: const InputDecoration(labelText: 'Every'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: DropdownButtonFormField<RecurrenceUnit>(
                          key: ValueKey('unit-$_customUnit'),
                          initialValue: _customUnit,
                          decoration: const InputDecoration(),
                          items: const [
                            DropdownMenuItem(
                              value: RecurrenceUnit.daily,
                              child: Text('day(s)'),
                            ),
                            DropdownMenuItem(
                              value: RecurrenceUnit.weekly,
                              child: Text('week(s)'),
                            ),
                            DropdownMenuItem(
                              value: RecurrenceUnit.monthly,
                              child: Text('month(s)'),
                            ),
                            DropdownMenuItem(
                              value: RecurrenceUnit.yearly,
                              child: Text('year(s)'),
                            ),
                          ],
                          onChanged: (value) => setState(
                            () => _customUnit = value ?? _customUnit,
                          ),
                        ),
                      ),
                    ],
                  ),
                  FieldErrorText(_fieldErrors['interval']),
                ],
                const SizedBox(height: 8),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.calendar_today_outlined),
                  title: Text(formatShortDate(_start)),
                  subtitle: Text(oneTime ? 'Due date' : 'First due date'),
                  onTap: () async {
                    final picked = await _pickDate(_start);
                    if (picked != null) {
                      setState(() => _start = dateOnly(picked));
                    }
                  },
                ),
                if (!oneTime) ...[
                  DropdownButtonFormField<_EndMode>(
                    key: ValueKey('end-$_endMode'),
                    initialValue: _endMode,
                    decoration: const InputDecoration(labelText: 'Ends'),
                    items: const [
                      DropdownMenuItem(
                        value: _EndMode.never,
                        child: Text('Never'),
                      ),
                      DropdownMenuItem(
                        value: _EndMode.onDate,
                        child: Text('On a date'),
                      ),
                      DropdownMenuItem(
                        value: _EndMode.afterCount,
                        child: Text('After a number of payments'),
                      ),
                    ],
                    onChanged: (value) =>
                        setState(() => _endMode = value ?? _endMode),
                  ),
                  if (_endMode == _EndMode.onDate)
                    ListTile(
                      key: _fieldErrors.keyFor('endDate'),
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.event_busy_outlined),
                      title: Text(
                        _endDate == null
                            ? 'Choose a date'
                            : formatShortDate(_endDate!),
                      ),
                      subtitle: const Text('Last day it can fall due'),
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
                  if (_endMode == _EndMode.onDate)
                    FieldErrorText(_fieldErrors['endDate']),
                  if (_endMode == _EndMode.afterCount) ...[
                    const SizedBox(height: 16),
                    TextField(
                      key: _fieldErrors.keyFor('count'),
                      controller: _count,
                      keyboardType: TextInputType.number,
                      onChanged: (_) =>
                          setState(() => _fieldErrors.remove('count')),
                      decoration: InputDecoration(
                        labelText: 'Number of payments',
                        errorText: _fieldErrors['count'],
                      ),
                    ),
                  ],
                ],
              ],
            ),
            FormSection(
              icon: Icons.payments_outlined,
              color: const Color(0xFF22C55E),
              title: 'Payment details',
              children: [
                if (accounts.isEmpty)
                  const Text('No accounts yet. You can still add one later.')
                else
                  DropdownButtonFormField<String?>(
                    key: ValueKey('account-$_accountId-${accounts.length}'),
                    initialValue: _accountId,
                    decoration: InputDecoration(
                      errorText: _fieldErrors['account'],
                      labelText: 'Pay from (optional)',
                      helperText:
                          'Sets the currency. You can pick another when paying.',
                    ),
                    items: [
                      const DropdownMenuItem<String?>(
                        value: null,
                        child: Text('Choose when paying'),
                      ),
                      for (final item in accounts)
                        DropdownMenuItem<String?>(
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
                  controller: _provider,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(
                    labelText: 'Provider (optional)',
                  ),
                ),
                const SizedBox(height: 16),
                DropdownButtonFormField<String?>(
                  key: ValueKey('method-$_paymentMethod'),
                  initialValue: _paymentMethod,
                  decoration: const InputDecoration(
                    labelText: 'Payment method',
                  ),
                  items: [
                    const DropdownMenuItem<String?>(
                      value: null,
                      child: Text('Not set'),
                    ),
                    for (final method in _paymentMethods)
                      DropdownMenuItem<String?>(
                        value: method,
                        child: Text(method),
                      ),
                  ],
                  onChanged: (value) => setState(() => _paymentMethod = value),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _notes,
                  textCapitalization: TextCapitalization.sentences,
                  maxLines: 3,
                  minLines: 1,
                  decoration: const InputDecoration(
                    labelText: 'Notes (optional)',
                  ),
                ),
              ],
            ),
            FormSection(
              icon: Icons.notifications_outlined,
              color: const Color(0xFFF59E0B),
              title: 'Reminders',
              children: [
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Remind me'),
                  subtitle: const Text(
                    'Notifications before and on the due dates',
                  ),
                  value: _remind,
                  onChanged: (value) => setState(() => _remind = value),
                ),
                if (_remind)
                  DropdownButtonFormField<int?>(
                    key: ValueKey('lead-$_leadOverride'),
                    initialValue: _leadOverride,
                    decoration: const InputDecoration(
                      labelText: 'Early reminder',
                    ),
                    items: const [
                      DropdownMenuItem<int?>(
                        value: null,
                        child: Text('Use my default'),
                      ),
                      DropdownMenuItem<int?>(value: 0, child: Text('None')),
                      DropdownMenuItem<int?>(
                        value: 1,
                        child: Text('1 day before'),
                      ),
                      DropdownMenuItem<int?>(
                        value: 2,
                        child: Text('2 days before'),
                      ),
                      DropdownMenuItem<int?>(
                        value: 3,
                        child: Text('3 days before'),
                      ),
                      DropdownMenuItem<int?>(
                        value: 5,
                        child: Text('5 days before'),
                      ),
                      DropdownMenuItem<int?>(
                        value: 7,
                        child: Text('7 days before'),
                      ),
                      DropdownMenuItem<int?>(
                        value: 14,
                        child: Text('14 days before'),
                      ),
                    ],
                    onChanged: (value) => setState(() => _leadOverride = value),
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
