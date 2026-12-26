import 'package:finance_planner/core/errors/result.dart';
import 'package:finance_planner/core/money/currencies.dart';
import 'package:finance_planner/core/money/money.dart';
import 'package:finance_planner/core/widgets/feedback.dart';
import 'package:finance_planner/features/accounts/data/account_repository.dart';
import 'package:finance_planner/features/accounts/domain/finance_account.dart';
import 'package:finance_planner/features/foundation/data/profile_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Creates an account, or edits [account].
class AccountEditorSheet extends ConsumerStatefulWidget {
  const AccountEditorSheet({this.account, super.key});

  final FinanceAccount? account;

  @override
  ConsumerState<AccountEditorSheet> createState() => _AccountEditorSheetState();
}

class _AccountEditorSheetState extends ConsumerState<AccountEditorSheet> {
  late final TextEditingController _name;
  late final TextEditingController _opening;
  late AccountType _type;
  String? _currency;
  String? _error;
  String? _openingError;
  String? _nameError;
  bool _busy = false;

  bool get _editing => widget.account != null;

  @override
  void initState() {
    super.initState();
    final account = widget.account;
    _name = TextEditingController(text: account?.name ?? '');
    _opening = TextEditingController(
      text: account == null || account.openingBalance.isZero
          ? ''
          : account.openingBalance.toDecimalString(),
    );
    _type = account?.type ?? AccountType.bank;
    _currency = account?.currencyCode;
  }

  @override
  void dispose() {
    _name.dispose();
    _opening.dispose();
    super.dispose();
  }

  Future<void> _save(String currency) async {
    final int opening;
    try {
      opening = _opening.text.trim().isEmpty
          ? 0
          : Money.parse(_opening.text, currencyCode: currency).minorUnits;
    } on FormatException {
      setState(
        () => _openingError = 'Enter the opening balance as a plain number',
      );
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _openingError = null;
      _nameError = null;
    });
    final repository = ref.read(accountRepositoryProvider);
    final result = _editing
        ? await repository.update(
            widget.account!.id,
            name: _name.text,
            type: _type,
            currencyCode: currency,
            openingBalanceMinor: opening,
          )
        : await repository.create(
            name: _name.text,
            type: _type,
            currencyCode: currency,
            openingBalanceMinor: opening,
          );
    if (!mounted) return;
    result.when(
      ok: (_) => Navigator.of(context).pop(),
      err: (failure) => setState(() {
        _busy = false;
        // A name that is empty, too long or already used belongs to the field.
        if (failure is ValidationFailure || failure is ConflictFailure) {
          _nameError = failure.message;
        } else {
          _error = failure.message;
        }
      }),
    );
  }

  Future<void> _delete() async {
    final confirmed = await confirmAction(
      context,
      title: 'Delete account?',
      message: 'This removes the account from your list.',
      confirmLabel: 'Delete',
    );
    if (!confirmed || !mounted) return;
    final result = await ref
        .read(accountRepositoryProvider)
        .delete(widget.account!.id);
    if (!mounted) return;
    result.when(
      ok: (_) => Navigator.of(context).pop(),
      err: (failure) =>
          showMessage(context, failure.message, kind: MessageKind.error),
    );
  }

  Future<void> _toggleArchive() async {
    final account = widget.account!;
    final result = await ref
        .read(accountRepositoryProvider)
        .setArchived(account.id, archived: !account.isArchived);
    if (!mounted) return;
    result.when(
      ok: (_) => Navigator.of(context).pop(),
      err: (failure) =>
          showMessage(context, failure.message, kind: MessageKind.error),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final defaultCurrency =
        ref.watch(defaultCurrencyProvider).value ?? fallbackDefaultCurrency;
    final currency = _currency ?? defaultCurrency;

    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _editing ? 'Edit account' : 'New account',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _name,
              autofocus: !_editing,
              textCapitalization: TextCapitalization.words,
              maxLength: 80,
              onChanged: (_) => setState(() => _nameError = null),
              decoration: InputDecoration(
                errorText: _nameError,
                labelText: 'Name',
              ),
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<AccountType>(
              initialValue: _type,
              decoration: const InputDecoration(labelText: 'Type'),
              items: [
                for (final type in AccountType.values)
                  DropdownMenuItem(value: type, child: Text(type.label)),
              ],
              onChanged: (value) {
                if (value != null) setState(() => _type = value);
              },
            ),
            const SizedBox(height: 16),
            DropdownButtonFormField<String>(
              key: ValueKey('currency-$currency'),
              initialValue: currency,
              decoration: const InputDecoration(
                labelText: 'Currency',
                helperText: 'Fixed once the account has transactions',
              ),
              items: [
                for (final info in supportedCurrencies)
                  DropdownMenuItem(
                    value: info.code,
                    child: Text('${info.code}  ${info.name}'),
                  ),
              ],
              onChanged: (value) => setState(() => _currency = value),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _opening,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
                signed: true,
              ),
              onChanged: (_) => setState(() => _openingError = null),
              decoration: InputDecoration(
                errorText: _openingError,
                labelText: 'Opening balance ($currency)',
                helperText: 'Use a minus sign for money owed, such as a card',
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(_error!, style: TextStyle(color: scheme.error)),
            ],
            const SizedBox(height: 20),
            Row(
              children: [
                if (_editing) ...[
                  TextButton(
                    onPressed: _busy ? null : _toggleArchive,
                    child: Text(
                      widget.account!.isArchived ? 'Unarchive' : 'Archive',
                    ),
                  ),
                  TextButton(
                    onPressed: _busy ? null : _delete,
                    child: Text(
                      'Delete',
                      style: TextStyle(color: scheme.error),
                    ),
                  ),
                ],
                const Spacer(),
                TextButton(
                  onPressed: _busy ? null : () => Navigator.of(context).pop(),
                  child: const Text('Cancel'),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: _busy ? null : () => _save(currency),
                  child: const Text('Save'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
