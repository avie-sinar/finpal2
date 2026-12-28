import 'package:finance_planner/core/widgets/picker_field.dart';
import 'package:finance_planner/features/calculators/domain/finance_math.dart';
import 'package:finance_planner/features/calculators/presentation/calculator_widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Simple interest and compound interest (with optional monthly savings).
class InterestCalculatorScreen extends ConsumerStatefulWidget {
  const InterestCalculatorScreen({super.key});

  @override
  ConsumerState<InterestCalculatorScreen> createState() =>
      _InterestCalculatorScreenState();
}

class _InterestCalculatorScreenState
    extends ConsumerState<InterestCalculatorScreen> {
  final _principal = TextEditingController();
  final _rate = TextEditingController();
  final _years = TextEditingController();
  final _monthly = TextEditingController();
  bool _compound = false;
  int _perYear = 12;

  static const _frequencies = <(String, int)>[
    ('Yearly', 1),
    ('Half-yearly', 2),
    ('Quarterly', 4),
    ('Monthly', 12),
    ('Daily', 365),
  ];

  @override
  void dispose() {
    _principal.dispose();
    _rate.dispose();
    _years.dispose();
    _monthly.dispose();
    super.dispose();
  }

  void _changed() => setState(() {});

  @override
  Widget build(BuildContext context) {
    final currency = calculatorCurrency(ref);
    final principal = parseAmount(_principal.text, currency);
    final rate = parseNumber(_rate.text);
    final years = parseNumber(_years.text);
    final monthly = _compound && _monthly.text.trim().isNotEmpty
        ? parseAmount(_monthly.text, currency)
        : 0;
    final inputs =
        principal != null &&
            rate != null &&
            years != null &&
            years > 0 &&
            monthly != null &&
            (principal > 0 || monthly > 0)
        ? (principal, rate, years, monthly)
        : null;

    return CalculatorPage(
      title: 'Interest calculator',
      children: [
        SegmentedButton<bool>(
          segments: const [
            ButtonSegment(value: false, label: Text('Simple')),
            ButtonSegment(value: true, label: Text('Compound')),
          ],
          selected: {_compound},
          onSelectionChanged: (value) =>
              setState(() => _compound = value.first),
        ),
        InputCard(
          children: [
            CalcAmountField(
              controller: _principal,
              label: _compound ? 'Starting amount' : 'Amount',
              currency: currency,
              onChanged: _changed,
            ),
            CalcNumberField(
              controller: _rate,
              label: 'Interest rate (% per year)',
              onChanged: _changed,
            ),
            CalcNumberField(
              controller: _years,
              label: 'Period (years)',
              decimals: 2,
              onChanged: _changed,
            ),
            if (_compound) ...[
              PickerField<int>(
                label: 'Interest added',
                value: _perYear,
                options: [
                  for (final (label, n) in _frequencies)
                    PickerOption(
                      value: n,
                      label: label,
                      icon: Icons.update,
                      color: const Color(0xFF6366F1),
                    ),
                ],
                onChanged: (value) =>
                    setState(() => _perYear = value ?? _perYear),
              ),
              CalcAmountField(
                controller: _monthly,
                label: 'Added every month (optional)',
                currency: currency,
                onChanged: _changed,
              ),
            ],
          ],
        ),
        if (inputs == null)
          const EnterValuesHint(
            message: 'Enter the amount, rate and period to see the result.',
          )
        else if (!_compound)
          ..._simple(currency, inputs.$1, inputs.$2, inputs.$3)
        else
          ..._compoundResult(
            currency,
            inputs.$1,
            inputs.$2,
            inputs.$3,
            inputs.$4,
          ),
      ],
    );
  }

  List<Widget> _simple(
    String currency,
    int principal,
    double rate,
    double years,
  ) {
    final interest = simpleInterestMinor(
      principalMinor: principal,
      ratePa: rate,
      years: years,
    );
    return [
      ResultHero(
        label: 'Interest earned',
        value: formatMoney(interest, currency),
        caption: 'Total: ${formatMoney(principal + interest, currency)}',
      ),
      ResultRows(
        rows: [
          ('Amount', formatMoney(principal, currency)),
          (
            'Interest each year',
            formatMoney(
              simpleInterestMinor(
                principalMinor: principal,
                ratePa: rate,
                years: 1,
              ),
              currency,
            ),
          ),
          ('Interest over the period', formatMoney(interest, currency)),
          ('Total at the end', formatMoney(principal + interest, currency)),
        ],
      ),
      const CalcNote(
        'Simple interest is not added to the amount, so it never '
        'earns interest of its own.',
      ),
    ];
  }

  List<Widget> _compoundResult(
    String currency,
    int principal,
    double rate,
    double years,
    int monthly,
  ) {
    final months = (years * 12).round();
    final result = compoundGrowth(
      principalMinor: principal,
      ratePa: rate,
      months: months,
      compoundsPerYear: _perYear,
      monthlyMinor: monthly,
    );
    return [
      ResultHero(
        label: 'Balance at the end',
        value: formatMoney(result.balanceMinor, currency),
        caption:
            'Interest earned: ${formatMoney(result.interestMinor, currency)}',
      ),
      ResultRows(
        rows: [
          ('Total put in', formatMoney(result.contributedMinor, currency)),
          ('Interest earned', formatMoney(result.interestMinor, currency)),
          (
            'Effective annual rate',
            formatPercent(effectiveAnnualRate(rate, _perYear)),
          ),
        ],
      ),
      ResultRows(
        title: 'Year by year',
        rows: [
          for (final row in result.rows)
            ('Year ${row.year}', formatMoney(row.balanceMinor, currency)),
        ],
      ),
    ];
  }
}
