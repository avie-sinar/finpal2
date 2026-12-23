import 'dart:io';

import 'package:finance_planner/app/router/app_router.dart';
import 'package:finance_planner/core/dates/local_date.dart';
import 'package:finance_planner/core/money/exchange_rate.dart';
import 'package:finance_planner/core/money/money.dart';
import 'package:finance_planner/core/money/quantity.dart';
import 'package:finance_planner/core/widgets/feedback.dart';
import 'package:finance_planner/features/accounts/data/account_repository.dart';
import 'package:finance_planner/features/accounts/domain/finance_account.dart';
import 'package:finance_planner/features/categories/data/category_repository.dart';
import 'package:finance_planner/features/categories/domain/category.dart';
import 'package:finance_planner/features/documents/data/document_providers.dart';
import 'package:finance_planner/features/documents/data/file_store.dart';
import 'package:finance_planner/features/documents/data/scan_providers.dart';
import 'package:finance_planner/features/documents/data/scan_session.dart';
import 'package:finance_planner/features/documents/domain/document_models.dart';
import 'package:finance_planner/features/documents/domain/receipt_draft.dart';
import 'package:finance_planner/features/foundation/data/profile_repository.dart';
import 'package:finance_planner/features/transactions/data/transaction_repository.dart';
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

class _ItemRow {
  _ItemRow(DraftItem item)
    : name = TextEditingController(text: item.name),
      quantity = TextEditingController(
        text: formatQuantityMilli(item.quantityMilli),
      ),
      price = TextEditingController(),
      discount = TextEditingController();

  final TextEditingController name;
  final TextEditingController quantity;
  final TextEditingController price;
  final TextEditingController discount;

  void dispose() {
    name.dispose();
    quantity.dispose();
    price.dispose();
    discount.dispose();
  }
}

/// Shows what was read from the receipt and lets the user fix it before
/// anything is saved. Fields the parser was unsure about are marked.
class ReceiptReviewScreen extends ConsumerStatefulWidget {
  const ReceiptReviewScreen({super.key});

  @override
  ConsumerState<ReceiptReviewScreen> createState() =>
      _ReceiptReviewScreenState();
}

class _ReceiptReviewScreenState extends ConsumerState<ReceiptReviewScreen> {
  final _merchant = TextEditingController();
  final _number = TextEditingController();
  final _subtotal = TextEditingController();
  final _tax = TextEditingController();
  final _service = TextEditingController();
  final _rounding = TextEditingController();
  final _total = TextEditingController();
  final _notes = TextEditingController();
  final _rate = TextEditingController();
  final List<_ItemRow> _items = [];

  late ScanSession _session;
  bool _ready = false;
  DocumentKind _kind = DocumentKind.receipt;
  DateTime? _date;
  String? _payment;
  String? _accountId;
  String? _categoryId;
  bool _createTransaction = true;
  String? _rateCurrency;
  bool _busy = false;
  String? _error;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_ready) return;
    final session = ref.read(scanSessionProvider);
    if (session == null) return;
    _session = session;
    _ready = true;
    final d = session.draft;
    _kind = d.kind;
    _date = d.date;
    _payment = d.paymentMethod;
    _merchant.text = d.merchant ?? '';
    _number.text = d.documentNumber ?? '';
    _subtotal.text = _plain(d.subtotalMinor, d.currencyCode);
    _tax.text = _plain(d.taxMinor, d.currencyCode);
    _service.text = _plain(d.serviceChargeMinor, d.currencyCode);
    _rounding.text = _plain(d.roundingMinor, d.currencyCode);
    _total.text = _plain(d.totalMinor, d.currencyCode);
    for (final item in d.items) {
      _items.add(
        _ItemRow(item)
          ..price.text = _plain(item.unitPriceMinor, d.currencyCode)
          ..discount.text = item.discountMinor == 0
              ? ''
              : _plain(item.discountMinor, d.currencyCode),
      );
    }
  }

  @override
  void dispose() {
    for (final c in [
      _merchant,
      _number,
      _subtotal,
      _tax,
      _service,
      _rounding,
      _total,
      _notes,
      _rate,
    ]) {
      c.dispose();
    }
    for (final row in _items) {
      row.dispose();
    }
    super.dispose();
  }

  String _plain(int? minor, String currency) => minor == null
      ? ''
      : Money(minor, currencyCode: currency).toDecimalString();

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _date ?? now,
      firstDate: DateTime(2000),
      lastDate: DateTime(now.year + 1, 12, 31),
    );
    if (picked != null) setState(() => _date = dateOnly(picked));
  }

  Future<void> _prefillRate(String currency, String base) async {
    final latest = await ref
        .read(transactionRepositoryProvider)
        .latestExchangeRateMicro(currency);
    if (!mounted || _rateCurrency != currency) return;
    setState(() {
      _rate.text = latest == null
          ? ''
          : formatExchangeRate(latest, from: currency, to: base);
    });
  }

  /// Builds the draft from the form, or sets [_error] and returns null.
  ReceiptDraft? _readForm(String currency) {
    String? problem;
    int? amount(TextEditingController c, String label) {
      if (c.text.trim().isEmpty) return null;
      try {
        return Money.parse(c.text, currencyCode: currency).minorUnits;
      } on FormatException {
        problem ??= '$label is not a valid amount';
        return null;
      }
    }

    final items = <DraftItem>[];
    for (var i = 0; i < _items.length; i++) {
      final row = _items[i];
      final n = i + 1;
      final price = amount(row.price, 'Item $n price');
      final discount = amount(row.discount, 'Item $n discount') ?? 0;
      int? quantity;
      try {
        quantity = parseQuantityMilli(row.quantity.text);
      } on FormatException {
        problem ??= 'Item $n needs a quantity such as 1 or 0.5';
      }
      if (price == null) problem ??= 'Item $n needs a price';
      if (row.name.text.trim().isEmpty) problem ??= 'Item $n needs a name';
      if (price != null && quantity != null) {
        items.add(
          DraftItem(
            name: row.name.text.trim(),
            quantityMilli: quantity,
            unitPriceMinor: price,
            discountMinor: discount,
          ),
        );
      }
    }

    final draft = ReceiptDraft(
      kind: _kind,
      currencyCode: currency,
      merchant: _merchant.text,
      date: _date,
      documentNumber: _number.text,
      subtotalMinor: amount(_subtotal, 'Subtotal'),
      taxMinor: amount(_tax, 'Tax'),
      serviceChargeMinor: amount(_service, 'Service charge'),
      roundingMinor: amount(_rounding, 'Rounding'),
      totalMinor: amount(_total, 'Total'),
      paymentMethod: _payment,
      items: items,
      notes: _notes.text,
      ocrStatus: _session.ocrStatus,
      ocrConfidence: _session.draft.ocrConfidence,
    );
    if (problem != null) {
      setState(() => _error = problem);
      return null;
    }
    return draft;
  }

  Future<bool> _confirmDuplicates(List<DuplicateMatch> matches) async {
    final answer = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Possible duplicate'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('You may have saved this receipt already:'),
            const SizedBox(height: 8),
            for (final m in matches)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  '${m.document.merchant ?? 'Unnamed'}'
                  '${m.document.documentDate == null ? '' : ', ${m.document.documentDate}'}'
                  ' (${m.reason.label})',
                ),
              ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Save anyway'),
          ),
        ],
      ),
    );
    return answer ?? false;
  }

  Future<void> _save(List<FinanceAccount> accounts, String base) async {
    setState(() => _error = null);
    FinanceAccount? account;
    for (final a in accounts) {
      if (a.id == _accountId) account = a;
    }
    if (_createTransaction && account == null) {
      setState(
        () => _error = 'Choose an account, or turn off "Record as expense"',
      );
      return;
    }
    final currency = account?.currencyCode ?? base;
    final draft = _readForm(currency);
    if (draft == null) return;

    int? rateMicro;
    if (_createTransaction && currency != base) {
      try {
        rateMicro = parseExchangeRateMicro(
          _rate.text,
          from: currency,
          to: base,
        );
      } on FormatException catch (e) {
        setState(() => _error = e.message);
        return;
      }
    }

    setState(() => _busy = true);
    final documents = ref.read(documentRepositoryProvider);
    final hash = contentHashForPages(_session.pages, _session.originals);
    final matches = await documents.findDuplicates(
      draft.toDuplicateQuery(hash),
    );
    if (matches.isNotEmpty && !(await _confirmDuplicates(matches))) {
      if (mounted) setState(() => _busy = false);
      return;
    }

    final result = await ref
        .read(receiptSaveServiceProvider)
        .save(
          document: draft.toDocumentInput(),
          pages: _session.pages,
          originals: _session.originals,
          transaction: _createTransaction
              ? draft.toTransactionInput(
                  accountId: account!.id,
                  categoryId: _categoryId,
                  fallbackDate: dateOnly(DateTime.now()),
                  exchangeRateMicro: rateMicro,
                )
              : null,
        );
    if (!mounted) return;
    result.when(
      ok: (saved) {
        ref.read(scanSessionProvider.notifier).clear();
        showMessage(context, 'Receipt saved');
        context.pushReplacement(AppRoutes.document(saved.document.id));
      },
      err: (failure) => setState(() {
        _busy = false;
        _error = failure.message;
      }),
    );
  }

  Future<void> _discard() async {
    final store = await ref.read(fileStoreProvider.future);
    for (final file in _session.allFiles) {
      await store.discard(file);
    }
    ref.read(scanSessionProvider.notifier).clear();
  }

  Future<void> _confirmLeave() async {
    final leave = await confirmAction(
      context,
      title: 'Discard this receipt?',
      message: 'Nothing has been saved yet.',
      confirmLabel: 'Discard',
    );
    if (!leave || !mounted) return;
    await _discard();
    if (mounted) context.pop();
  }

  InputDecoration _decoration(String label, {DraftField? field}) {
    final flagged = field != null && _session.check.contains(field);
    return InputDecoration(
      labelText: label,
      border: const OutlineInputBorder(),
      helperText: flagged ? 'Please check' : null,
      suffixIcon: flagged
          ? Icon(
              Icons.error_outline,
              color: Theme.of(context).colorScheme.tertiary,
            )
          : null,
    );
  }

  Widget _amountField(
    TextEditingController c,
    String label,
    String currency, {
    DraftField? field,
  }) {
    return TextField(
      controller: c,
      decoration: _decoration('$label ($currency)', field: field),
      keyboardType: const TextInputType.numberWithOptions(
        decimal: true,
        signed: true,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!_ready) {
      return Scaffold(
        appBar: AppBar(title: const Text('Review receipt')),
        body: const Center(child: Text('Nothing to review.')),
      );
    }

    final base =
        ref.watch(defaultCurrencyProvider).value ?? fallbackDefaultCurrency;
    final accounts = [
      for (final item
          in ref.watch(accountsWithBalancesProvider).value ??
              const <AccountBalance>[])
        if (!item.account.isArchived) item.account,
    ];
    final categories =
        ref.watch(categoriesProvider).value ?? const <FinanceCategory>[];

    _accountId ??= accounts.isEmpty ? null : accounts.first.id;
    FinanceAccount? account;
    for (final a in accounts) {
      if (a.id == _accountId) account = a;
    }
    final currency = account?.currencyCode ?? base;
    final foreign = _createTransaction && currency != base;
    if (foreign && _rateCurrency != currency) {
      _rateCurrency = currency;
      _prefillRate(currency, base);
    }

    final parents = {for (final c in categories) c.id: c};
    final categoryOptions = [
      for (final c in categories)
        if (c.kind != CategoryKind.income)
          (
            id: c.id,
            label: c.parentId == null
                ? c.name
                : '${parents[c.parentId]?.name ?? ''} > ${c.name}',
          ),
    ]..sort((a, b) => a.label.compareTo(b.label));
    final validCategory = categoryOptions.any((o) => o.id == _categoryId)
        ? _categoryId
        : null;

    final scheme = Theme.of(context).colorScheme;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _confirmLeave();
      },
      child: Scaffold(
        appBar: AppBar(title: const Text('Review receipt')),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            SizedBox(
              height: 120,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  for (final page in _session.pages)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: InkWell(
                        onTap: () => showDialog<void>(
                          context: context,
                          builder: (_) => Dialog(
                            child: InteractiveViewer(
                              child: Image.file(File(page.tempPath)),
                            ),
                          ),
                        ),
                        child: Image.file(
                          File(page.tempPath),
                          height: 120,
                          errorBuilder: (context, error, stack) =>
                              const Icon(Icons.broken_image_outlined, size: 48),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            for (final warning in _session.warnings)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(warning, style: TextStyle(color: scheme.tertiary)),
              ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              children: [
                for (final kind in DocumentKind.values)
                  ChoiceChip(
                    label: Text(kind.label),
                    selected: _kind == kind,
                    onSelected: (_) => setState(() => _kind = kind),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _merchant,
              decoration: _decoration('Merchant', field: DraftField.merchant),
              textCapitalization: TextCapitalization.words,
            ),
            const SizedBox(height: 16),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.calendar_today_outlined),
              title: Text(_date == null ? 'Not read' : formatShortDate(_date!)),
              subtitle: Text(
                _session.check.contains(DraftField.date)
                    ? 'Date (please check)'
                    : 'Date',
              ),
              onTap: _pickDate,
            ),
            TextField(
              controller: _number,
              decoration: _decoration(
                'Document number',
                field: DraftField.documentNumber,
              ),
            ),
            const SizedBox(height: 16),
            _amountField(
              _subtotal,
              'Subtotal',
              currency,
              field: DraftField.subtotal,
            ),
            const SizedBox(height: 12),
            _amountField(_tax, 'Tax', currency, field: DraftField.tax),
            const SizedBox(height: 12),
            _amountField(
              _service,
              'Service charge',
              currency,
              field: DraftField.serviceCharge,
            ),
            const SizedBox(height: 12),
            _amountField(
              _rounding,
              'Rounding',
              currency,
              field: DraftField.rounding,
            ),
            const SizedBox(height: 12),
            _amountField(_total, 'Total', currency, field: DraftField.total),
            const SizedBox(height: 16),
            DropdownButtonFormField<String?>(
              key: ValueKey('payment-$_payment'),
              initialValue: _payment,
              decoration: _decoration(
                'Payment method',
                field: DraftField.paymentMethod,
              ),
              items: [
                const DropdownMenuItem<String?>(
                  value: null,
                  child: Text('Not set'),
                ),
                for (final m in _paymentMethods)
                  DropdownMenuItem<String?>(value: m, child: Text(m)),
              ],
              onChanged: (v) => setState(() => _payment = v),
            ),
            const SizedBox(height: 24),
            Row(
              children: [
                Text('Items', style: Theme.of(context).textTheme.titleMedium),
                if (_session.check.contains(DraftField.items))
                  const Padding(
                    padding: EdgeInsets.only(left: 8),
                    child: Text('(suggestions, please check)'),
                  ),
              ],
            ),
            for (var i = 0; i < _items.length; i++)
              Card(
                margin: const EdgeInsets.only(top: 8),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _items[i].name,
                              decoration: const InputDecoration(
                                labelText: 'Item',
                              ),
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.close),
                            tooltip: 'Remove item',
                            onPressed: () => setState(() {
                              _items.removeAt(i).dispose();
                            }),
                          ),
                        ],
                      ),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _items[i].quantity,
                              decoration: const InputDecoration(
                                labelText: 'Qty',
                              ),
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextField(
                              controller: _items[i].price,
                              decoration: const InputDecoration(
                                labelText: 'Price',
                              ),
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextField(
                              controller: _items[i].discount,
                              decoration: const InputDecoration(
                                labelText: 'Discount',
                              ),
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => setState(
                  () => _items.add(
                    _ItemRow(
                      const DraftItem(
                        name: '',
                        quantityMilli: 1000,
                        unitPriceMinor: 0,
                      ),
                    )..price.clear(),
                  ),
                ),
                icon: const Icon(Icons.add),
                label: const Text('Add item'),
              ),
            ),
            const Divider(height: 32),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Record as expense'),
              subtitle: const Text('Creates a transaction with this receipt'),
              value: _createTransaction,
              onChanged: (v) => setState(() => _createTransaction = v),
            ),
            if (_createTransaction) ...[
              if (accounts.isEmpty)
                Text(
                  'Create an account first (More > Accounts).',
                  style: TextStyle(color: scheme.error),
                )
              else
                DropdownButtonFormField<String>(
                  key: ValueKey('account-$_accountId-${accounts.length}'),
                  initialValue: _accountId,
                  decoration: const InputDecoration(
                    labelText: 'Account',
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    for (final a in accounts)
                      DropdownMenuItem(
                        value: a.id,
                        child: Text('${a.name} (${a.currencyCode})'),
                      ),
                  ],
                  onChanged: (v) => setState(() => _accountId = v),
                ),
              const SizedBox(height: 16),
              DropdownButtonFormField<String?>(
                key: ValueKey('category-$validCategory'),
                initialValue: validCategory,
                decoration: const InputDecoration(
                  labelText: 'Category',
                  border: OutlineInputBorder(),
                ),
                items: [
                  const DropdownMenuItem<String?>(
                    value: null,
                    child: Text('No category'),
                  ),
                  for (final o in categoryOptions)
                    DropdownMenuItem<String?>(
                      value: o.id,
                      child: Text(o.label),
                    ),
                ],
                onChanged: (v) => setState(() => _categoryId = v),
              ),
              if (foreign) ...[
                const SizedBox(height: 16),
                TextField(
                  controller: _rate,
                  decoration: InputDecoration(
                    labelText: '1 $currency = ? $base',
                    border: const OutlineInputBorder(),
                  ),
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                ),
              ],
            ],
            const SizedBox(height: 16),
            TextField(
              controller: _notes,
              decoration: const InputDecoration(
                labelText: 'Notes',
                border: OutlineInputBorder(),
              ),
              maxLines: 3,
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(_error!, style: TextStyle(color: scheme.error)),
              ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: _busy ? null : () => _save(accounts, base),
              child: Text(_busy ? 'Saving...' : 'Save'),
            ),
          ],
        ),
      ),
    );
  }
}
