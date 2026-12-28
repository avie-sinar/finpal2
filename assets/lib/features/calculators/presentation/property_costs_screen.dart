import 'package:finance_planner/core/widgets/picker_field.dart';
import 'package:finance_planner/features/calculators/domain/planning_math.dart';
import 'package:finance_planner/features/calculators/presentation/calculator_widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Stamp duty and legal fees of buying a home in Malaysia.
class PropertyCostsScreen extends ConsumerStatefulWidget {
  const PropertyCostsScreen({super.key});

  @override
  ConsumerState<PropertyCostsScreen> createState() =>
      _PropertyCostsScreenState();
}

class _PropertyCostsScreenState extends ConsumerState<PropertyCostsScreen> {
  final _price = TextEditingController();
  final _loanPercent = TextEditingController(text: '90');
  bool _foreign = false;
  bool _firstHome = false;
  bool _developer = false;
  bool _sst = true;

  @override
  void dispose() {
    _price.dispose();
    _loanPercent.dispose();
    super.dispose();
  }

  void _changed() => setState(() {});

  @override
  Widget build(BuildContext context) {
    final currency = calculatorCurrency(ref);
    final price = parseAmount(_price.text, currency);
    final percent = parseNumber(_loanPercent.text);

    final inputs =
        price != null &&
            price > 0 &&
            percent != null &&
            percent >= 0 &&
            percent <= 100
        ? (price, (price * percent / 100).round())
        : null;

    return CalculatorPage(
      title: 'Home buying costs',
      children: [
        InputCard(
          children: [
            CalcAmountField(
              controller: _price,
              label: 'Property price',
              currency: currency,
              onChanged: _changed,
            ),
            CalcNumberField(
              controller: _loanPercent,
              label: 'Loan (% of price)',
              helper: '0 if you pay in cash',
              decimals: 2,
              onChanged: _changed,
            ),
            PickerField<bool>(
              label: 'Buyer',
              value: _foreign,
              options: const [
                PickerOption(
                  value: false,
                  label: 'Malaysian citizen or PR',
                  icon: Icons.person_outline,
                  color: Color(0xFF3B82F6),
                ),
                PickerOption(
                  value: true,
                  label: 'Foreign buyer (residential)',
                  icon: Icons.public,
                  color: Color(0xFFF59E0B),
                ),
              ],
              onChanged: (value) =>
                  setState(() => _foreign = value ?? _foreign),
            ),
            if (!_foreign)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('First home, up to RM500,000'),
                subtitle: const Text(
                  'Exempt from transfer and loan agreement stamp duty if you '
                  'qualify',
                ),
                value: _firstHome,
                onChanged: (value) => setState(() => _firstHome = value),
              ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Bought from a developer'),
              subtitle: const Text('Solicitors give a discount on the fees'),
              value: _developer,
              onChanged: (value) => setState(() => _developer = value),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Add 8% SST on legal fees'),
              value: _sst,
              onChanged: (value) => setState(() => _sst = value),
            ),
          ],
        ),
        if (inputs == null)
          const EnterValuesHint(message: 'Enter the property price.')
        else
          ..._result(currency, inputs.$1, inputs.$2),
        const CalcNote(
          'An estimate. It leaves out valuation, disbursements, agent fees, '
          'RPGT and anything a developer or bank adds. Rates and exemptions '
          'change, so check the Stamp Office and your solicitor.',
        ),
      ],
    );
  }

  List<Widget> _result(String currency, int price, int loan) {
    final costs = propertyCosts(
      priceMinor: price,
      loanMinor: loan,
      foreignBuyer: _foreign,
      firstHomeExemption: _firstHome,
      developerPurchase: _developer,
      sstPct: _sst ? 8 : 0,
    );
    final downPayment = price - loan;
    return [
      ResultHero(
        label: 'Estimated costs on top of the price',
        value: formatMoney(costs.totalMinor, currency),
        caption:
            'Cash needed up front: '
            '${formatMoney(downPayment + costs.totalMinor, currency)}',
      ),
      ResultRows(
        title: 'Stamp duty',
        rows: [
          ('Transfer (MOT)', formatMoney(costs.transferDutyMinor, currency)),
          ('Loan agreement', formatMoney(costs.loanDutyMinor, currency)),
          (
            'Sale and purchase agreement',
            formatMoney(costs.spaDutyMinor, currency),
          ),
          ('Total stamp duty', formatMoney(costs.stampDutyMinor, currency)),
        ],
      ),
      ResultRows(
        title: 'Legal fees',
        rows: [
          (
            'Sale and purchase agreement',
            formatMoney(costs.spaLegalMinor, currency),
          ),
          ('Loan agreement', formatMoney(costs.loanLegalMinor, currency)),
          if (_sst) ('SST (8%)', formatMoney(costs.sstMinor, currency)),
          ('Total legal fees', formatMoney(costs.legalMinor, currency)),
        ],
      ),
      ResultRows(
        rows: [
          ('Down payment', formatMoney(downPayment, currency)),
          ('Costs above', formatMoney(costs.totalMinor, currency)),
          (
            'Cash needed up front',
            formatMoney(downPayment + costs.totalMinor, currency),
          ),
        ],
      ),
    ];
  }
}
