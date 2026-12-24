import 'package:finance_planner/core/dates/local_date.dart';
import 'package:finance_planner/core/money/exchange_rate.dart';
import 'package:finance_planner/core/money/money.dart';
import 'package:finance_planner/core/money/money_math.dart';
import 'package:finance_planner/core/money/quantity.dart';
import 'package:finance_planner/core/widgets/feedback.dart';
import 'package:finance_planner/core/widgets/field_errors.dart';
import 'package:finance_planner/core/widgets/form_section.dart';
import 'package:finance_planner/core/widgets/money_text.dart';
import 'package:finance_planner/features/accounts/data/account_repository.dart';
import 'package:finance_planner/features/accounts/domain/finance_account.dart';
import 'package:finance_planner/features/categories/data/category_repository.dart';
import 'package:finance_planner/features/categories/domain/category.dart';
import 'package:finance_planner/features/foundation/data/profile_repository.dart';
import 'package:finance_planner/features/transactions/data/transaction_repository.dart';
import 'package:finance_planner/features/transactions/domain/ledger_transaction.dart';
import 'package:finance_planner/features/transactions/domain/transaction_input.dart';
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

/// One editable item line.
class _ItemDraft {
  _ItemDraft({
    this.id,
    String name = '',
    String quantity = '1',
    String price = '',
    String discount = '',
    this.categoryId,
  }) : name = TextEditingController(text: name),
       quantity = TextEditingController(text: quantity),
       price = TextEditingController(text: price),
       discount = TextEditingController(text: discount);

  final String? id;
  final TextEditingController name;
  final TextEditingController quantity;
  final TextEditingController price;
  final TextEditingController discount;
  String? categoryId;

  void dispose() {
    name.dispose();
    quantity.dispose();
    price.dispose();
    discount.dispose();
  }
}

/// Adds a transaction, or edits the one with [transactionId].
class TransactionFormScreen extends ConsumerStatefulWidget {
  const TransactionFormScreen({this.transactionId, super.key});

  final String? transactionId;

  @override
  ConsumerState<TransactionFormScreen> createState() =>
      _TransactionFormScreenState();
}

class _TransactionFormScreenState extends ConsumerState<TransactionFormScreen> {
  final _title = TextEditingController();
  final _amount = TextEditingController();
  final _notes = TextEditingController();
  final _rate = TextEditingController();
  final _rounding = TextEditingController();
  final List<_ItemDraft> _items = [];

  TxType _type = TxType.expense;
  DateTime _date = dateOnly(DateTime.now());
  String? _accountId;
  String? _toAccountId;
  String? _categoryId;
  String? _paymentMethod;
  bool _showItems = false;
  bool _totalFromItems = true;

  /// The account currency the rate field was last prepared for, and whether
  /// the user has typed their own rate since.
  String? _rateCurrency;
  bool _rateTouched = false;
  bool _rateAutoFilled = false;

  bool _loading = false;
  bool _notFound = false;
  bool _busy = false;
  String? _error;
  final _fieldErrors = FieldErrors();

  bool get _editing => widget.transactionId != null;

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
    _title.dispose();
    _amount.dispose();
    _notes.dispose();
    _rate.dispose();
    _rounding.dispose();
    for (final item in _items) {
      item.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    final base = await ref.read(profileRepositoryProvider).defaultCurrency();
    final tx = await ref
        .read(transactionRepositoryProvider)
        .getById(widget.transactionId!);
    if (!mounted) return;
    if (tx == null) {
      setState(() {
        _loading = false;
        _notFound = true;
      });
      return;
    }
    final currency = tx.amount.currencyCode;
    setState(() {
      _type = tx.type;
      _date = tx.occurredOn;
      _accountId = tx.accountId;
      _toAccountId = tx.toAccountId;
      _categoryId = tx.categoryId;
      _paymentMethod = tx.paymentMethod;
      _title.text = tx.title;
      _notes.text = tx.notes ?? '';
      _showItems = tx.items.isNotEmpty;
      _totalFromItems = tx.totalMode == TotalMode.fromItems;
      _amount.text = tx.amount.toDecimalString();
      _rounding.text = tx.roundingAdjustmentMinor == 0
          ? ''
          : Money(
              tx.roundingAdjustmentMinor,
              currencyCode: currency,
            ).toDecimalString();
      if (currency != base) {
        _rate.text = formatExchangeRate(
          tx.exchangeRateMicro,
          from: currency,
          to: base,
        );
      }
      for (final item in tx.items) {
        _items.add(
          _ItemDraft(
            id: item.id,
            name: item.name,
            quantity: formatQuantityMilli(item.quantityMilli),
            price: Money(
              item.unitPriceMinor,
              currencyCode: currency,
            ).toDecimalString(),
            discount: item.discountMinor == 0
                ? ''
                : Money(
                    item.discountMinor,
                    currencyCode: currency,
                  ).toDecimalString(),
            categoryId: item.categoryId,
          ),
        );
      }
      _loading = false;
    });
  }

  /// Starts a new transaction's rate from the latest one in the same foreign
  /// currency. The user's own typing always wins.
  Future<void> _prefillRate(String currency, String base) async {
    int? latest;
    if (currency != base) {
      latest = await ref
          .read(transactionRepositoryProvider)
          .latestExchangeRateMicro(currency);
    }
    if (!mounted || _rateTouched || _rateCurrency != currency) return;
    setState(() {
      _rateAutoFilled = latest != null;
      _rate.text = latest == null
          ? ''
          : formatExchangeRate(latest, from: currency, to: base);
    });
  }

  int? _tryMinor(String text, String currency) {
    if (text.trim().isEmpty) return null;
    try {
      return Money.parse(text, currencyCode: currency).minorUnits;
    } on FormatException {
      return null;
    }
  }

  int? _tryQuantity(String text) {
    try {
      return parseQuantityMilli(text);
    } on FormatException {
      return null;
    }
  }

  /// Sum of the item lines that can be read so far, for the live total.
  int _itemsSubtotal(String currency) {
    var sum = 0;
    for (final item in _items) {
      final price = _tryMinor(item.price.text, currency);
      if (price == null) continue;
      final quantity = _tryQuantity(item.quantity.text);
      if (quantity == null) continue;
      final discount = _tryMinor(item.discount.text, currency) ?? 0;
      sum += itemLineTotalMinor(
        quantityMilli: quantity,
        unitPriceMinor: price,
        discountMinor: discount,
      );
    }
    return sum;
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

  /// Reads the form. Returns null after setting [_error] when something
  /// cannot be understood.
  TransactionInput? _buildInput({
    required String accountId,
    required String currency,
    required String base,
    required List<FinanceCategory> categories,
  }) {
    _fieldErrors.clear();
    var title = _title.text.trim();
    if (title.isEmpty) {
      if (_type == TxType.transfer) {
        title = 'Transfer';
      } else if (_categoryId != null) {
        for (final category in categories) {
          if (category.id == _categoryId) title = category.name;
        }
      }
    }
    if (title.isEmpty) _fieldErrors['title'] = 'Enter a title';

    final useItems = _showItems && _type != TxType.transfer;
    final itemInputs = <ItemInput>[];
    if (useItems) {
      var row = 0;
      for (final draft in _items) {
        row += 1;
        final price = _tryMinor(draft.price.text, currency);
        if (price == null) {
          _fieldErrors['item$row.price'] = 'Enter a valid price';
        }
        final quantity = _tryQuantity(draft.quantity.text);
        if (quantity == null) {
          _fieldErrors['item$row.quantity'] = 'Use a number such as 1 or 0.5';
        }
        final discountText = draft.discount.text.trim();
        final discount = discountText.isEmpty
            ? 0
            : _tryMinor(discountText, currency);
        if (discount == null) {
          _fieldErrors['item$row.discount'] = 'Enter a valid discount';
        }
        if (price != null && quantity != null && discount != null) {
          itemInputs.add(
            ItemInput(
              id: draft.id,
              name: draft.name.text,
              quantityMilli: quantity,
              unitPriceMinor: price,
              discountMinor: discount,
              categoryId: draft.categoryId,
            ),
          );
        }
      }
    }

    final fromItems = useItems && _totalFromItems;
    var manualAmount = 0;
    var rounding = 0;
    if (fromItems) {
      final text = _rounding.text.trim();
      if (text.isNotEmpty) {
        final parsed = _tryMinor(text, currency);
        if (parsed == null) {
          _fieldErrors['rounding'] = 'Enter a valid number';
        } else {
          rounding = parsed;
        }
      }
    } else {
      final parsed = _tryMinor(_amount.text, currency);
      if (parsed == null) {
        _fieldErrors['amount'] =
            'Enter the amount as a plain number, such as 12.50';
      } else {
        manualAmount = parsed;
      }
    }

    int? rate;
    if (currency != base) {
      try {
        rate = parseExchangeRateMicro(_rate.text, from: currency, to: base);
      } on FormatException {
        _fieldErrors['rate'] = 'Enter the exchange rate to $base, such as 4.45';
      }
    }

    if (_fieldErrors.isNotEmpty) {
      _fieldErrors.scrollToFirst([
        'amount',
        'rate',
        'title',
        for (var i = 1; i <= _items.length; i++) ...[
          'item$i.price',
          'item$i.quantity',
          'item$i.discount',
        ],
        'rounding',
      ]);
      return null;
    }

    return TransactionInput(
      title: title,
      type: _type,
      occurredOn: _date,
      accountId: accountId,
      toAccountId: _type == TxType.transfer ? _toAccountId : null,
      categoryId: _type == TxType.transfer ? null : _categoryId,
      paymentMethod: _paymentMethod,
      notes: _notes.text,
      totalMode: fromItems ? TotalMode.fromItems : TotalMode.manual,
      manualAmountMinor: manualAmount,
      roundingAdjustmentMinor: rounding,
      exchangeRateMicro: rate,
      items: itemInputs,
    );
  }

  Future<void> _save({
    required String accountId,
    required String currency,
    required String base,
    required List<FinanceCategory> categories,
  }) async {
    setState(() {
      _error = null;
      _busy = true;
    });
    final input = _buildInput(
      accountId: accountId,
      currency: currency,
      base: base,
      categories: categories,
    );
    if (input == null) {
      setState(() => _busy = false);
      return;
    }
    final repository = ref.read(transactionRepositoryProvider);
    final String? failure;
    if (_editing) {
      final result = await repository.update(widget.transactionId!, input);
      failure = result.when(ok: (_) => null, err: (f) => f.message);
    } else {
      final result = await repository.create(input);
      failure = result.when(ok: (_) => null, err: (f) => f.message);
    }
    if (!mounted) return;
    final problem = failure;
    if (problem != null) {
      setState(() => _showFailure(problem));
      return;
    }
    context.pop();
  }

  /// Puts a failure from saving under the field it is about, or at the
  /// bottom when it is not about one.
  void _showFailure(String message) {
    _busy = false;
    final lower = message.toLowerCase();
    String? field;
    if (lower.contains('item category')) {
      field = null;
    } else if (lower.contains('transfer to') ||
        lower.contains('two different') ||
        lower.contains('destination') ||
        lower.contains('transfers between')) {
      field = 'toAccount';
    } else if (lower.contains('category')) {
      field = 'category';
    } else if (lower.startsWith('choose an account')) {
      field = 'account';
    } else if (lower.contains('title')) {
      field = 'title';
    }
    if (field == null) {
      _error = message;
    } else {
      _fieldErrors[field] = message;
      _fieldErrors.scrollToFirst([field]);
    }
  }

  Future<void> _delete() async {
    final confirmed = await confirmAction(
      context,
      title: 'Delete transaction?',
      message: 'It will be removed from your accounts and reports.',
      confirmLabel: 'Delete',
    );
    if (!confirmed || !mounted) return;
    final repository = ref.read(transactionRepositoryProvider);
    final id = widget.transactionId!;
    final result = await repository.softDelete(id);
    if (!mounted) return;
    result.when(
      ok: (_) {
        final messenger = ScaffoldMessenger.of(context);
        context.pop();
        messenger
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              // A message with an action stays on screen unless told otherwise.
              persist: false,
              content: const Text('Transaction deleted'),
              action: SnackBarAction(
                label: 'Undo',
                onPressed: () => repository.restore(id),
              ),
            ),
          );
      },
      err: (failure) => setState(() => _error = failure.message),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return Scaffold(
        appBar: AppBar(title: const Text('Edit transaction')),
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    if (_notFound) {
      return Scaffold(
        appBar: AppBar(title: const Text('Edit transaction')),
        body: const Center(child: Text('This transaction no longer exists.')),
      );
    }

    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final base =
        ref.watch(defaultCurrencyProvider).value ?? fallbackDefaultCurrency;
    final allAccounts =
        ref.watch(accountsWithBalancesProvider).value ??
        const <AccountBalance>[];
    final categories =
        ref.watch(categoriesProvider).value ?? const <FinanceCategory>[];

    // Archived accounts stay selectable only while a transaction uses them.
    final accounts = [
      for (final item in allAccounts)
        if (!item.account.isArchived ||
            item.account.id == _accountId ||
            item.account.id == _toAccountId)
          item.account,
    ];
    final accountId =
        _accountId ?? (accounts.isEmpty ? null : accounts.first.id);
    FinanceAccount? account;
    for (final candidate in accounts) {
      if (candidate.id == accountId) account = candidate;
    }
    final currency = account?.currencyCode ?? base;
    final foreign = currency != base;

    if (!_editing && account != null && currency != _rateCurrency) {
      _rateCurrency = currency;
      _rateTouched = false;
      _rateAutoFilled = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _prefillRate(currency, base);
      });
    }

    final kinds = _type == TxType.income
        ? const {CategoryKind.income}
        : const {CategoryKind.expense, CategoryKind.commitment};
    final categoryOptions = _categoryOptions(categories, kinds);
    final validCategory =
        categoryOptions.any((option) => option.category.id == _categoryId)
        ? _categoryId
        : null;

    final subtotal = _itemsSubtotal(currency);
    final roundingMinor = _tryMinor(_rounding.text, currency) ?? 0;
    final useItems = _showItems && _type != TxType.transfer;
    final fromItems = useItems && _totalFromItems;

    return Scaffold(
      appBar: AppBar(
        title: Text(_editing ? 'Edit transaction' : 'Add transaction'),
        actions: [
          if (_editing)
            IconButton(
              tooltip: 'Delete',
              icon: const Icon(Icons.delete_outline),
              onPressed: _busy ? null : _delete,
            ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: FilledButton(
            onPressed: _busy || accountId == null
                ? null
                : () => _save(
                    accountId: accountId,
                    currency: currency,
                    base: base,
                    categories: categories,
                  ),
            child: Text(_editing ? 'Save changes' : 'Save'),
          ),
        ),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SegmentedButton<TxType>(
              segments: [
                for (final type in TxType.values)
                  ButtonSegment(value: type, label: Text(type.label)),
              ],
              selected: {_type},
              onSelectionChanged: (selection) => setState(() {
                _type = selection.first;
                _categoryId = null;
                if (_type == TxType.transfer) _showItems = false;
              }),
            ),
            const SizedBox(height: 16),
            FormSection(
              icon: Icons.account_balance_wallet_outlined,
              color: const Color(0xFF3B82F6),
              title: 'Account and amount',
              children: [
                if (accounts.isEmpty)
                  Text(
                    'Create an account first (More > Accounts).',
                    style: TextStyle(color: scheme.error),
                  )
                else
                  DropdownButtonFormField<String>(
                    key: ValueKey('account-$accountId-${accounts.length}'),
                    initialValue: accountId,
                    decoration: InputDecoration(
                      errorText: _fieldErrors['account'],
                      labelText: _type == TxType.transfer
                          ? 'From account'
                          : 'Account',
                    ),
                    items: [
                      for (final item in accounts)
                        DropdownMenuItem(
                          value: item.id,
                          child: Text('${item.name} (${item.currencyCode})'),
                        ),
                    ],
                    onChanged: (value) => setState(() {
                      _accountId = value;
                      if (_toAccountId == value) _toAccountId = null;
                      _fieldErrors
                        ..remove('account')
                        ..remove('toAccount');
                    }),
                  ),
                if (_type == TxType.transfer) ...[
                  const SizedBox(height: 16),
                  DropdownButtonFormField<String>(
                    key: ValueKey('to-$_toAccountId-$accountId'),
                    initialValue: _toAccountId,
                    decoration: InputDecoration(
                      labelText: 'To account',
                      helperText: 'Must use the same currency',
                      errorText: _fieldErrors['toAccount'],
                    ),
                    items: [
                      for (final item in accounts)
                        if (item.id != accountId &&
                            item.currencyCode == currency)
                          DropdownMenuItem(
                            value: item.id,
                            child: Text('${item.name} ($currency)'),
                          ),
                    ],
                    onChanged: (value) => setState(() {
                      _toAccountId = value;
                      _fieldErrors.remove('toAccount');
                    }),
                  ),
                ],
                const SizedBox(height: 16),
                if (!fromItems)
                  TextField(
                    key: _fieldErrors.keyFor('amount'),
                    controller: _amount,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    onChanged: (_) =>
                        setState(() => _fieldErrors.remove('amount')),
                    decoration: InputDecoration(
                      labelText: 'Amount ($currency)',
                      errorText: _fieldErrors['amount'],
                    ),
                  ),
                if (foreign) ...[
                  const SizedBox(height: 16),
                  TextField(
                    key: _fieldErrors.keyFor('rate'),
                    controller: _rate,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    onChanged: (_) => setState(() {
                      _rateTouched = true;
                      _rateAutoFilled = false;
                      _fieldErrors.remove('rate');
                    }),
                    decoration: InputDecoration(
                      errorText: _fieldErrors['rate'],
                      labelText: '1 $currency = ? $base',
                      helperText: _rateAutoFilled
                          ? 'From your latest $currency transaction. '
                                'Change it if the rate is different today.'
                          : 'Your own rate, up to 6 decimal places',
                    ),
                  ),
                ],
              ],
            ),
            FormSection(
              icon: Icons.edit_note,
              color: const Color(0xFF14B8A6),
              title: 'Details',
              children: [
                TextField(
                  key: _fieldErrors.keyFor('title'),
                  controller: _title,
                  textCapitalization: TextCapitalization.sentences,
                  onChanged: (_) =>
                      setState(() => _fieldErrors.remove('title')),
                  decoration: InputDecoration(
                    errorText: _fieldErrors['title'],
                    labelText: 'Title',
                    helperText: _type == TxType.transfer
                        ? 'Optional'
                        : 'Optional if you choose a category',
                  ),
                ),
                const SizedBox(height: 16),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.calendar_today_outlined),
                  title: Text(formatShortDate(_date)),
                  subtitle: const Text('Date'),
                  onTap: _pickDate,
                ),
                if (_type != TxType.transfer) ...[
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String?>(
                    key: ValueKey('category-$_type-$validCategory'),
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
                      for (final option in categoryOptions)
                        DropdownMenuItem<String?>(
                          value: option.category.id,
                          child: Text(option.label),
                        ),
                    ],
                    onChanged: (value) => setState(() {
                      _categoryId = value;
                      _fieldErrors.remove('category');
                    }),
                  ),
                ],
                const SizedBox(height: 16),
                DropdownButtonFormField<String?>(
                  key: ValueKey('payment-$_paymentMethod'),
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
                  decoration: const InputDecoration(labelText: 'Notes'),
                ),
              ],
            ),
            if (_type != TxType.transfer)
              FormSection(
                icon: Icons.format_list_bulleted,
                color: const Color(0xFFF59E0B),
                title: 'Items',
                children: [
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Itemise this transaction'),
                    subtitle: const Text('List what was bought, line by line'),
                    value: _showItems,
                    onChanged: (value) => setState(() {
                      _showItems = value;
                      if (value && _items.isEmpty) _items.add(_ItemDraft());
                    }),
                  ),
                  if (useItems) ...[
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Work out the total from the items'),
                      value: _totalFromItems,
                      onChanged: (value) =>
                          setState(() => _totalFromItems = value),
                    ),
                    for (var i = 0; i < _items.length; i++)
                      _ItemEditor(
                        key: ObjectKey(_items[i]),
                        draft: _items[i],
                        number: i + 1,
                        currency: currency,
                        errors: _fieldErrors,
                        categoryOptions: categoryOptions,
                        onChanged: () => setState(() {}),
                        onRemove: () => setState(() {
                          _items.removeAt(i).dispose();
                        }),
                      ),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        onPressed: () =>
                            setState(() => _items.add(_ItemDraft())),
                        icon: const Icon(Icons.add),
                        label: const Text('Add item'),
                      ),
                    ),
                    if (fromItems) ...[
                      const SizedBox(height: 8),
                      TextField(
                        key: _fieldErrors.keyFor('rounding'),
                        controller: _rounding,
                        onChanged: (_) =>
                            setState(() => _fieldErrors.remove('rounding')),
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                          signed: true,
                        ),
                        decoration: InputDecoration(
                          errorText: _fieldErrors['rounding'],
                          labelText: 'Rounding ($currency)',
                          helperText:
                              'The rounding line printed on the receipt',
                          suffixIcon: currency == 'MYR'
                              ? TextButton(
                                  onPressed: () => setState(() {
                                    final adjustment =
                                        malaysianCashRoundingAdjustment(
                                          subtotal,
                                        );
                                    _rounding.text = adjustment == 0
                                        ? ''
                                        : Money(
                                            adjustment,
                                            currencyCode: currency,
                                          ).toDecimalString();
                                  }),
                                  child: const Text('5 sen'),
                                )
                              : null,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Text('Total', style: text.titleMedium),
                          const Spacer(),
                          MoneyText(
                            Money(
                              subtotal + roundingMinor,
                              currencyCode: currency,
                            ),
                            style: text.titleMedium,
                          ),
                        ],
                      ),
                    ] else if (_items.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Text('Items add up to', style: text.bodyMedium),
                          const Spacer(),
                          MoneyText(Money(subtotal, currencyCode: currency)),
                        ],
                      ),
                    ],
                  ],
                ],
              ),
            if (_error != null) ...[
              const SizedBox(height: 16),
              Text(_error!, style: TextStyle(color: scheme.error)),
            ],
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }

  List<_CategoryOption> _categoryOptions(
    List<FinanceCategory> categories,
    Set<CategoryKind> kinds,
  ) {
    final ofKinds = [
      for (final category in categories)
        if (kinds.contains(category.kind)) category,
    ];
    final options = <_CategoryOption>[];
    for (final parent in ofKinds.where((c) => !c.isSubcategory)) {
      options.add(_CategoryOption(parent, parent.name));
      for (final child in ofKinds.where((c) => c.parentId == parent.id)) {
        options.add(_CategoryOption(child, '${parent.name} › ${child.name}'));
      }
    }
    return options;
  }
}

class _CategoryOption {
  const _CategoryOption(this.category, this.label);

  final FinanceCategory category;
  final String label;
}

class _ItemEditor extends StatelessWidget {
  const _ItemEditor({
    required this.draft,
    required this.number,
    required this.currency,
    required this.errors,
    required this.categoryOptions,
    required this.onChanged,
    required this.onRemove,
    super.key,
  });

  final _ItemDraft draft;
  final int number;
  final String currency;
  final FieldErrors errors;
  final List<_CategoryOption> categoryOptions;
  final VoidCallback onChanged;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    const decimal = TextInputType.numberWithOptions(decimal: true);
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  'Item $number',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                const Spacer(),
                IconButton(
                  tooltip: 'Remove item $number',
                  icon: const Icon(Icons.close),
                  onPressed: onRemove,
                ),
              ],
            ),
            TextField(
              controller: draft.name,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(labelText: 'Name'),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    key: errors.keyFor('item$number.quantity'),
                    controller: draft.quantity,
                    keyboardType: decimal,
                    onChanged: (_) {
                      errors.remove('item$number.quantity');
                      onChanged();
                    },
                    decoration: InputDecoration(
                      labelText: 'Qty',
                      errorText: errors['item$number.quantity'],
                      errorMaxLines: 3,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  flex: 2,
                  child: TextField(
                    key: errors.keyFor('item$number.price'),
                    controller: draft.price,
                    keyboardType: decimal,
                    onChanged: (_) {
                      errors.remove('item$number.price');
                      onChanged();
                    },
                    decoration: InputDecoration(
                      errorText: errors['item$number.price'],
                      errorMaxLines: 3,
                      labelText: 'Unit price ($currency)',
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            TextField(
              key: errors.keyFor('item$number.discount'),
              controller: draft.discount,
              keyboardType: decimal,
              onChanged: (_) {
                errors.remove('item$number.discount');
                onChanged();
              },
              decoration: InputDecoration(
                errorText: errors['item$number.discount'],
                labelText: 'Discount ($currency)',
              ),
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<String?>(
              key: ValueKey('item-cat-$number-${draft.categoryId}'),
              initialValue:
                  categoryOptions.any((o) => o.category.id == draft.categoryId)
                  ? draft.categoryId
                  : null,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Category (optional)',
                helperText: 'Leave empty to use the transaction category',
              ),
              items: [
                const DropdownMenuItem<String?>(
                  value: null,
                  child: Text('Same as transaction'),
                ),
                for (final option in categoryOptions)
                  DropdownMenuItem<String?>(
                    value: option.category.id,
                    child: Text(option.label),
                  ),
              ],
              onChanged: (value) {
                draft.categoryId = value;
                onChanged();
              },
            ),
          ],
        ),
      ),
    );
  }
}
