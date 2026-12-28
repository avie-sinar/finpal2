import 'package:finance_planner/features/calculators/domain/planning_math.dart';
import 'package:finance_planner/features/calculators/presentation/calculator_widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// What prices will be, and what money will buy, after some years of
/// inflation.
class InflationScreen extends ConsumerStatefulWidget {
  const InflationScreen({super.key});

  @override
  ConsumerState<InflationScreen> createState() => _InflationScreenState();
}

class _InflationScreenState extends ConsumerState<InflationScreen> {
  final _amount = TextEditingController();
  final _inflation = TextEditingController(text: '3');
  final _years = TextEditingController();
  final _return = TextEditingController();

  @override
  void dispose() {
    _amount.dispose();
    _inflation.dispose();
    _years.dispose();
    _return.dispose();
    super.dispose();
  }

  void _changed() => setState(() {});

  @override
  Widget build(BuildContext context) {
    final currency = calculatorCurrency(ref);
    final amount = parseAmount(_amount.text, currency);
    final inflation = parseNumber(_inflation.text);
    final years = parseNumber(_years.text);
    final nominal = parseNumber(_return.text);

    final ready =
        amount != null &&
            amount > 0 &&
            inflation != null &&
            inflation > -100 &&
            years != null &&
            years > 0
        ? (amount, inflation, years)
        : null;

    return CalculatorPage(
      title: 'Inflation calculator',
      children: [
        InputCard(
          children: [
            CalcAmountField(
              controller: _amount,
              label: 'Amount today',
              currency: currency,
              onChanged: _changed,
            ),
            CalcNumberField(
              controller: _inflation,
              label: 'Inflation (% per year)',
              helper: 'Use your own guess; around 2 to 3% is common',
              onChanged: _changed,
            ),
            CalcNumberField(
              controller: _years,
              label: 'Years from now',
              decimals: 2,
              onChanged: _changed,
            ),
            CalcNumberField(
              controller: _return,
              label: 'Your savings or investment return (% per year), optional',
              onChanged: _changed,
            ),
          ],
        ),
        if (ready == null)
          const EnterValuesHint(
            message: 'Enter an amount and the number of years.',
          )
        else ...[
          ResultHero(
            label: 'What costs this today will cost',
            value: formatMoney(
              futureCostMinor(ready.$1, ready.$2, ready.$3),
              currency,
            ),
            caption: 'In ${_yearsText(ready.$3)}',
          ),
          ResultRows(
            rows: [
              ('Amount today', formatMoney(ready.$1, currency)),
              (
                'Its buying power in ${_yearsText(ready.$3)}, in today\'s money',
                formatMoney(
                  todaysValueMinor(ready.$1, ready.$2, ready.$3),
                  currency,
                ),
              ),
              if (nominal != null) ...[
                (
                  'Real return after inflation',
                  '${formatPercent(realReturnPct(nominal, ready.$2))} p.a.',
                ),
              ],
            ],
          ),
        ],
      ],
    );
  }

  String _yearsText(double years) => years == years.roundToDouble()
      ? '${years.round()} ${years.round() == 1 ? 'year' : 'years'}'
      : '$years years';
}
