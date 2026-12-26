import 'package:finance_planner/app/router/app_router.dart';
import 'package:finance_planner/core/money/currencies.dart';
import 'package:finance_planner/core/money/exchange_rate.dart';
import 'package:finance_planner/core/money/money.dart';
import 'package:finance_planner/core/widgets/app_card.dart';
import 'package:finance_planner/core/widgets/feedback.dart';
import 'package:finance_planner/features/foundation/data/currency_change_service.dart';
import 'package:finance_planner/features/foundation/data/profile_repository.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// Settings > Default currency: the currency the Dashboard, reports, budgets
/// and planner are shown in.
class DefaultCurrencyScreen extends ConsumerStatefulWidget {
  const DefaultCurrencyScreen({super.key});

  @override
  ConsumerState<DefaultCurrencyScreen> createState() =>
      _DefaultCurrencyScreenState();
}

class _DefaultCurrencyScreenState extends ConsumerState<DefaultCurrencyScreen> {
  final TextEditingController _rate = TextEditingController();
  String? _target;
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _rate.dispose();
    super.dispose();
  }

  int? _rateMicro(String old) {
    final target = _target;
    if (target == null) return null;
    try {
      return parseExchangeRateMicro(_rate.text, from: old, to: target);
    } on FormatException {
      return null;
    }
  }

  Future<void> _change(String old) async {
    final target = _target;
    if (target == null) {
      setState(() => _error = 'Choose the new default currency');
      return;
    }
    final micro = _rateMicro(old);
    if (micro == null) {
      setState(
        () => _error =
            'Enter the exchange rate as a positive number, up to 6 decimals',
      );
      return;
    }
    setState(() => _error = null);
    final choice = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Change the default currency to $target?'),
        content: Text(
          'Your past transactions, budgets and planner figures will be '
          're-valued once from $old to $target at the rate you entered. '
          'Amounts in each account stay as they are.\n\n'
          'This cannot be reversed exactly, because of rounding. Back up '
          'first if you want to keep a copy of the current figures.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop('cancel'),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop('backup'),
            child: const Text('Back up first'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop('change'),
            child: const Text('Change'),
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (choice == 'backup') {
      await context.push(AppRoutes.backup);
      return;
    }
    if (choice != 'change') return;
    setState(() => _busy = true);
    final result = await ref
        .read(currencyChangeServiceProvider)
        .change(newCurrency: target, rateMicro: micro);
    if (!mounted) return;
    setState(() => _busy = false);
    result.when(
      ok: (summary) {
        ref
          ..invalidate(profileRepositoryProvider)
          ..invalidate(defaultCurrencyProvider);
        showMessage(context, 'The default currency is now $target');
        context.pop();
      },
      err: (failure) =>
          showMessage(context, failure.message, kind: MessageKind.error),
    );
  }

  @override
  Widget build(BuildContext context) {
    final old =
        ref.watch(defaultCurrencyProvider).value ?? fallbackDefaultCurrency;
    final scheme = Theme.of(context).colorScheme;
    final target = _target;
    final micro = _rateMicro(old);
    String? example;
    if (target != null && micro != null) {
      final sample = Money(
        100 * _pow10(currencyExponent(old)),
        currencyCode: old,
      );
      final converted = sample.convertTo(target, rateMicro: micro);
      example =
          '${sample.toDecimalString()} $old becomes '
          '${converted.toDecimalString()} $target';
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Default currency')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Current default',
                  style: Theme.of(context).textTheme.labelLarge,
                ),
                const SizedBox(height: 4),
                Text(
                  '$old  ${currencyName(old)}',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 12),
                Text(
                  'The Dashboard, reports, budgets and planner are shown in '
                  'this currency. Each account keeps its own currency.',
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Change it',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  key: ValueKey('target-$old'),
                  initialValue: target,
                  decoration: const InputDecoration(
                    labelText: 'New default currency',
                  ),
                  items: [
                    for (final info in supportedCurrencies)
                      if (info.code != old)
                        DropdownMenuItem(
                          value: info.code,
                          child: Text('${info.code}  ${info.name}'),
                        ),
                  ],
                  onChanged: _busy
                      ? null
                      : (value) => setState(() {
                          _target = value;
                          _error = null;
                        }),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _rate,
                  enabled: !_busy,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                  ],
                  onChanged: (_) => setState(() => _error = null),
                  decoration: InputDecoration(
                    labelText: target == null
                        ? 'Exchange rate'
                        : '1 $old = how many $target?',
                    helperText: 'Used once, for everything already recorded',
                  ),
                ),
                if (example != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    example,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
                if (_error != null) ...[
                  const SizedBox(height: 8),
                  Text(_error!, style: TextStyle(color: scheme.error)),
                ],
              ],
            ),
          ),
          const SizedBox(height: 16),
          FutureBuilder<CurrencyChangeSummary>(
            future: ref.read(currencyChangeServiceProvider).preview(),
            builder: (context, snapshot) {
              final data = snapshot.data;
              if (data == null) return const SizedBox.shrink();
              return Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Text(
                  'This will re-value ${data.transactions} transactions, '
                  '${data.budgetLimits} budget limits and '
                  '${data.planFigures} planner months.',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              );
            },
          ),
          FilledButton(
            onPressed: _busy ? null : () => _change(old),
            child: Text(_busy ? 'Changing…' : 'Change default currency'),
          ),
        ],
      ),
    );
  }
}

int _pow10(int exponent) {
  var result = 1;
  for (var i = 0; i < exponent; i++) {
    result *= 10;
  }
  return result;
}
