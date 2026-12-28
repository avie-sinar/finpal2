import 'package:finance_planner/core/money/money.dart';
import 'package:finance_planner/core/money/money_formatter.dart';
import 'package:finance_planner/core/money/money_input.dart';
import 'package:finance_planner/core/widgets/amount_field.dart';
import 'package:finance_planner/core/widgets/app_card.dart';
import 'package:finance_planner/core/widgets/list_widgets.dart';
import 'package:finance_planner/features/foundation/data/profile_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// The default currency, falling back to MYR while it loads.
String calculatorCurrency(WidgetRef ref) =>
    ref.watch(defaultCurrencyProvider).value ?? fallbackDefaultCurrency;

/// A plain number from a field, or null when it is empty or not a number
/// (a formula is only worked out when Enter is pressed).
double? parseNumber(String text) {
  final cleaned = text.replaceAll(',', '').trim();
  if (cleaned.isEmpty) return null;
  final value = double.tryParse(cleaned);
  return value != null && value.isFinite ? value : null;
}

/// An amount of money from a field, in minor units, or null.
int? parseAmount(String text, String currency) =>
    parseMinorUnits(text, currency);

String formatMoney(int minor, String currency) =>
    const MoneyFormatter().format(Money(minor, currencyCode: currency));

String formatPercent(double value, {int places = 2}) =>
    '${value.toStringAsFixed(places)}%';

/// "5 years 3 months", "8 months", "1 year".
String formatDuration(int months) {
  final years = months ~/ 12;
  final rest = months % 12;
  final parts = <String>[
    if (years > 0) '$years ${years == 1 ? 'year' : 'years'}',
    if (rest > 0) '$rest ${rest == 1 ? 'month' : 'months'}',
  ];
  return parts.isEmpty ? '0 months' : parts.join(' ');
}

/// A money field that also takes a formula.
class CalcAmountField extends StatelessWidget {
  const CalcAmountField({
    required this.controller,
    required this.label,
    required this.currency,
    required this.onChanged,
    this.helper,
    super.key,
  });

  final TextEditingController controller;
  final String label;
  final String currency;
  final VoidCallback onChanged;
  final String? helper;

  @override
  Widget build(BuildContext context) {
    return AmountField(
      controller: controller,
      decimals: currencyExponent(currency),
      onChanged: (_) => onChanged(),
      decoration: InputDecoration(
        labelText: '$label ($currency)',
        helperText: helper,
      ),
    );
  }
}

/// A plain number field (rate, years, age) that also takes a formula.
class CalcNumberField extends StatelessWidget {
  const CalcNumberField({
    required this.controller,
    required this.label,
    required this.onChanged,
    this.helper,
    this.decimals = 4,
    super.key,
  });

  final TextEditingController controller;
  final String label;
  final VoidCallback onChanged;
  final String? helper;
  final int decimals;

  @override
  Widget build(BuildContext context) {
    return AmountField(
      controller: controller,
      decimals: decimals,
      trimZeros: true,
      onChanged: (_) => onChanged(),
      decoration: InputDecoration(labelText: label, helperText: helper),
    );
  }
}

/// The shared page layout of a calculator: a scrolling list of cards.
class CalculatorPage extends StatelessWidget {
  const CalculatorPage({
    required this.title,
    required this.children,
    super.key,
  });

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          for (final child in children)
            Padding(padding: const EdgeInsets.only(bottom: 12), child: child),
        ],
      ),
    );
  }
}

/// The big answer at the top of the results.
class ResultHero extends StatelessWidget {
  const ResultHero({
    required this.label,
    required this.value,
    this.caption,
    super.key,
  });

  final String label;
  final String value;
  final String? caption;

  @override
  Widget build(BuildContext context) {
    final onPrimary = Theme.of(context).colorScheme.onPrimary;
    final text = Theme.of(context).textTheme;
    return HeroSurface(
      child: SizedBox(
        width: double.infinity,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: text.labelLarge?.copyWith(
                color: onPrimary.withValues(alpha: 0.85),
              ),
            ),
            const SizedBox(height: 4),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                value,
                style: text.headlineMedium?.copyWith(
                  color: onPrimary,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            if (caption != null) ...[
              const SizedBox(height: 4),
              Text(
                caption!,
                style: text.bodySmall?.copyWith(
                  color: onPrimary.withValues(alpha: 0.85),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// A card of label and value rows.
class ResultRows extends StatelessWidget {
  const ResultRows({required this.rows, this.title, super.key});

  final String? title;
  final List<(String, String)> rows;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (title != null) ...[
            Text(title!, style: text.titleMedium),
            const SizedBox(height: 8),
          ],
          for (final (label, value) in rows)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(
                      label,
                      style: text.bodyMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    value,
                    textAlign: TextAlign.end,
                    style: text.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// A card with a heading, the fields of one calculator.
class InputCard extends StatelessWidget {
  const InputCard({required this.children, this.title, super.key});

  final String? title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (title != null) ...[
            Text(title!, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 12),
          ],
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) const SizedBox(height: 12),
            children[i],
          ],
        ],
      ),
    );
  }
}

/// A small grey note under the results.
class CalcNote extends StatelessWidget {
  const CalcNote(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Text(
        text,
        style: Theme.of(context).textTheme.bodySmall?.copyWith(
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

/// Shown while the inputs are not enough to work anything out.
class EnterValuesHint extends StatelessWidget {
  const EnterValuesHint({
    this.message = 'Fill in the fields above.',
    super.key,
  });

  final String message;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      child: Row(
        children: [
          Icon(
            Icons.calculate_outlined,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
          const SizedBox(width: 12),
          Expanded(child: Text(message)),
        ],
      ),
    );
  }
}
