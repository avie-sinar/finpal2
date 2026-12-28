import 'package:finance_planner/core/widgets/picker_field.dart';
import 'package:finance_planner/features/calculators/domain/finance_math.dart';
import 'package:finance_planner/features/calculators/presentation/calculator_widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Monthly EPF contribution and a projection of the savings at retirement.
class EpfCalculatorScreen extends ConsumerStatefulWidget {
  const EpfCalculatorScreen({super.key});

  @override
  ConsumerState<EpfCalculatorScreen> createState() =>
      _EpfCalculatorScreenState();
}

class _EpfCalculatorScreenState extends ConsumerState<EpfCalculatorScreen> {
  final _wage = TextEditingController();
  final _balance = TextEditingController();
  final _age = TextEditingController();
  final _retire = TextEditingController(text: '55');
  final _growth = TextEditingController(text: '3');
  final _dividend = TextEditingController(text: '5.5');
  final _employee = TextEditingController();
  EpfAgeGroup _group = EpfAgeGroup.below60;

  @override
  void dispose() {
    _wage.dispose();
    _balance.dispose();
    _age.dispose();
    _retire.dispose();
    _growth.dispose();
    _dividend.dispose();
    _employee.dispose();
    super.dispose();
  }

  void _changed() => setState(() {});

  @override
  Widget build(BuildContext context) {
    const currency = 'MYR';
    final wage = parseAmount(_wage.text, currency);
    final employeeOverride = _employee.text.trim().isEmpty
        ? null
        : parseNumber(_employee.text);
    final employeeValid =
        _employee.text.trim().isEmpty ||
        (employeeOverride != null &&
            employeeOverride >= 0 &&
            employeeOverride <= 100);

    final contribution = wage != null && wage > 0 && employeeValid
        ? epfContribution(
            wageMinor: wage,
            age: _group,
            employeeRate: employeeOverride,
          )
        : null;

    final balance = _balance.text.trim().isEmpty
        ? 0
        : parseAmount(_balance.text, currency);
    final age = parseNumber(_age.text)?.floor();
    final retire = parseNumber(_retire.text)?.floor();
    final growth = parseNumber(_growth.text);
    final dividend = parseNumber(_dividend.text);
    final projection =
        wage != null &&
            wage > 0 &&
            balance != null &&
            age != null &&
            retire != null &&
            age >= 15 &&
            retire > age &&
            retire <= 100 &&
            growth != null &&
            dividend != null &&
            employeeValid
        ? projectEpf(
            currentBalanceMinor: balance,
            wageMinor: wage,
            currentAge: age,
            retireAge: retire,
            salaryGrowthPct: growth,
            dividendPct: dividend,
            employeeRateBelow60: employeeOverride,
          )
        : null;

    return CalculatorPage(
      title: 'EPF calculator',
      children: [
        InputCard(
          title: 'Your contribution',
          children: [
            CalcAmountField(
              controller: _wage,
              label: 'Monthly wage',
              currency: currency,
              onChanged: _changed,
            ),
            PickerField<EpfAgeGroup>(
              label: 'Age group',
              value: _group,
              options: [
                for (final g in EpfAgeGroup.values)
                  PickerOption(
                    value: g,
                    label: g.label,
                    icon: Icons.cake_outlined,
                    color: const Color(0xFF14B8A6),
                  ),
              ],
              onChanged: (value) => setState(() => _group = value ?? _group),
            ),
            CalcNumberField(
              controller: _employee,
              label: 'Your own share (% of wage), optional',
              helper:
                  'Leave blank for ${epfDefaultEmployeeRate(_group).toStringAsFixed(0)}%. Change '
                  'it if you contribute more or less.',
              onChanged: _changed,
            ),
          ],
        ),
        if (contribution == null)
          const EnterValuesHint(message: 'Enter your monthly wage.')
        else ...[
          ResultHero(
            label: 'Monthly EPF contribution',
            value: formatMoney(contribution.totalMinor, currency),
            caption:
                'Employer ${formatPercent(contribution.employerRate, places: 0)}'
                ' + you ${formatPercent(contribution.employeeRate, places: 1)}',
          ),
          ResultRows(
            rows: [
              (
                'You (${formatPercent(contribution.employeeRate, places: 1)})',
                formatMoney(contribution.employeeMinor, currency),
              ),
              (
                'Employer (${formatPercent(contribution.employerRate, places: 0)})',
                formatMoney(contribution.employerMinor, currency),
              ),
              (
                'Total each month',
                formatMoney(contribution.totalMinor, currency),
              ),
              (
                'Total each year',
                formatMoney(contribution.totalMinor * 12, currency),
              ),
            ],
          ),
        ],
        InputCard(
          title: 'Savings at retirement',
          children: [
            CalcAmountField(
              controller: _balance,
              label: 'EPF balance now',
              currency: currency,
              onChanged: _changed,
            ),
            Row(
              children: [
                Expanded(
                  child: CalcNumberField(
                    controller: _age,
                    label: 'Your age',
                    decimals: 0,
                    onChanged: _changed,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: CalcNumberField(
                    controller: _retire,
                    label: 'Retire at',
                    decimals: 0,
                    onChanged: _changed,
                  ),
                ),
              ],
            ),
            CalcNumberField(
              controller: _growth,
              label: 'Wage growth (% per year)',
              onChanged: _changed,
            ),
            CalcNumberField(
              controller: _dividend,
              label: 'Dividend (% per year)',
              helper:
                  'EPF paid 6.15% for 2025. Use a lower figure to be '
                  'careful.',
              onChanged: _changed,
            ),
          ],
        ),
        if (projection == null)
          const EnterValuesHint(
            message:
                'Enter your wage, age and retirement age to project '
                'your savings.',
          )
        else ...[
          ResultHero(
            label: 'Estimated savings at ${_retire.text.trim()}',
            value: formatMoney(projection.balanceMinor, currency),
            caption: 'After ${projection.years.length} years',
          ),
          ResultRows(
            rows: [
              ('Balance now', formatMoney(projection.startMinor, currency)),
              (
                'Your contributions',
                formatMoney(projection.employeeMinor, currency),
              ),
              (
                'Employer contributions',
                formatMoney(projection.employerMinor, currency),
              ),
              ('Dividends', formatMoney(projection.dividendMinor, currency)),
            ],
          ),
          ResultRows(
            title: 'Balance at the end of each year',
            rows: [
              for (final y in projection.years)
                ('Age ${y.age + 1}', formatMoney(y.balanceMinor, currency)),
            ],
          ),
        ],
        const CalcNote(
          'An estimate. Employer rates used: 13% up to RM5,000 a month, 12% '
          'above, and 4% from age 60 (nothing from you from 60 unless you '
          'choose to). Each share is rounded up to the next ringgit; EPF\'s '
          'own table can differ by a ringgit or two. The dividend is not '
          'guaranteed. Check kwsp.gov.my for current rates.',
        ),
      ],
    );
  }
}
