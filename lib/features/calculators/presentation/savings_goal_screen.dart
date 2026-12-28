import 'package:finance_planner/app/router/app_router.dart';
import 'package:finance_planner/features/calculators/domain/finance_math.dart';
import 'package:finance_planner/features/calculators/presentation/calculator_widgets.dart';
import 'package:finance_planner/features/savings/domain/savings_models.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// How much to save each month to reach a goal, or how long it will take.
class SavingsGoalScreen extends ConsumerStatefulWidget {
  const SavingsGoalScreen({super.key});

  @override
  ConsumerState<SavingsGoalScreen> createState() => _SavingsGoalScreenState();
}

class _SavingsGoalScreenState extends ConsumerState<SavingsGoalScreen> {
  final _target = TextEditingController();
  final _current = TextEditingController();
  final _rate = TextEditingController(text: '0');
  final _years = TextEditingController();
  final _monthly = TextEditingController();
  bool _findMonthly = true;

  @override
  void dispose() {
    _target.dispose();
    _current.dispose();
    _rate.dispose();
    _years.dispose();
    _monthly.dispose();
    super.dispose();
  }

  void _changed() => setState(() {});

  @override
  Widget build(BuildContext context) {
    final currency = calculatorCurrency(ref);
    final target = parseAmount(_target.text, currency);
    final current = _current.text.trim().isEmpty
        ? 0
        : parseAmount(_current.text, currency);
    final rate = parseNumber(_rate.text);
    final years = parseNumber(_years.text);
    final monthly = parseAmount(_monthly.text, currency);

    final common =
        target != null && target > 0 && current != null && rate != null;
    final months = years == null ? null : (years * 12).round();

    return CalculatorPage(
      title: 'Savings goal',
      children: [
        SegmentedButton<bool>(
          segments: const [
            ButtonSegment(value: true, label: Text('How much a month')),
            ButtonSegment(value: false, label: Text('How long')),
          ],
          selected: {_findMonthly},
          onSelectionChanged: (value) =>
              setState(() => _findMonthly = value.first),
        ),
        InputCard(
          children: [
            CalcAmountField(
              controller: _target,
              label: 'Goal',
              currency: currency,
              onChanged: _changed,
            ),
            CalcAmountField(
              controller: _current,
              label: 'Saved already (optional)',
              currency: currency,
              onChanged: _changed,
            ),
            CalcNumberField(
              controller: _rate,
              label: 'Interest or return (% per year)',
              helper: 'Use 0 if the money earns nothing',
              onChanged: _changed,
            ),
            if (_findMonthly)
              CalcNumberField(
                controller: _years,
                label: 'Time to reach it (years)',
                decimals: 2,
                onChanged: _changed,
              )
            else
              CalcAmountField(
                controller: _monthly,
                label: 'Saved each month',
                currency: currency,
                onChanged: _changed,
              ),
          ],
        ),
        ..._result(currency, common, target, current, rate, months, monthly),
        if (common)
          OutlinedButton.icon(
            onPressed: () => context.push(
              AppRoutes.savingsNew,
              extra: GoalInput(
                name: '',
                targetMinor: target,
                currencyCode: currency,
                startMinor: current,
                returnPct: rate,
                targetDate: _findMonthly && months != null && months >= 1
                    ? DateTime.now().add(
                        Duration(days: (months * 30.4375).round()),
                      )
                    : null,
              ),
            ),
            icon: const Icon(Icons.flag_outlined),
            label: const Text('Save as a goal'),
          ),
      ],
    );
  }

  List<Widget> _result(
    String currency,
    bool common,
    int? target,
    int? current,
    double? rate,
    int? months,
    int? monthly,
  ) {
    if (!common || target == null || current == null || rate == null) {
      return const [EnterValuesHint(message: 'Enter your goal to begin.')];
    }
    if (_findMonthly) {
      if (months == null || months < 1) {
        return const [
          EnterValuesHint(message: 'Enter how many years you have.'),
        ];
      }
      final need = monthlySavingNeeded(
        targetMinor: target,
        currentMinor: current,
        ratePa: rate,
        months: months,
      );
      final grown = compoundGrowth(
        principalMinor: current,
        ratePa: rate,
        months: months,
        monthlyMinor: need,
      );
      return [
        ResultHero(
          label: 'Save each month',
          value: formatMoney(need, currency),
          caption: need == 0
              ? 'You have reached this goal already'
              : 'For ${formatDuration(months)}',
        ),
        ResultRows(
          rows: [
            ('Goal', formatMoney(target, currency)),
            ('You put in', formatMoney(grown.contributedMinor, currency)),
            ('Interest earned', formatMoney(grown.interestMinor, currency)),
          ],
        ),
      ];
    }
    if (monthly == null || monthly <= 0) {
      return const [
        EnterValuesHint(message: 'Enter how much you can save each month.'),
      ];
    }
    final needed = monthsToGoal(
      targetMinor: target,
      currentMinor: current,
      monthlyMinor: monthly,
      ratePa: rate,
    );
    if (needed == null) {
      return const [
        EnterValuesHint(
          message: 'At this rate the goal is more than 100 years away.',
        ),
      ];
    }
    final grown = compoundGrowth(
      principalMinor: current,
      ratePa: rate,
      months: needed,
      monthlyMinor: monthly,
    );
    return [
      ResultHero(
        label: 'Time to reach the goal',
        value: formatDuration(needed),
        caption: 'Saving ${formatMoney(monthly, currency)} a month',
      ),
      ResultRows(
        rows: [
          ('Goal', formatMoney(target, currency)),
          ('You put in', formatMoney(grown.contributedMinor, currency)),
          ('Interest earned', formatMoney(grown.interestMinor, currency)),
        ],
      ),
    ];
  }
}
