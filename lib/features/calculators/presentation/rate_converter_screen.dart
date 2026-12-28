import 'package:finance_planner/core/widgets/picker_field.dart';
import 'package:finance_planner/features/calculators/domain/finance_math.dart';
import 'package:finance_planner/features/calculators/presentation/calculator_widgets.dart';
import 'package:material_ui/material_ui.dart';

/// Converts between flat and effective rates, and between a nominal rate and
/// its effective annual rate when interest is compounded.
class RateConverterScreen extends StatefulWidget {
  const RateConverterScreen({super.key});

  @override
  State<RateConverterScreen> createState() => _RateConverterScreenState();
}

class _RateConverterScreenState extends State<RateConverterScreen> {
  final _flat = TextEditingController();
  final _term = TextEditingController();
  final _nominal = TextEditingController();
  bool _fromFlat = true;
  bool _fromNominal = true;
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
    _flat.dispose();
    _term.dispose();
    _nominal.dispose();
    super.dispose();
  }

  void _changed() => setState(() {});

  @override
  Widget build(BuildContext context) {
    final flat = parseNumber(_flat.text);
    final years = parseNumber(_term.text);
    final months = years == null ? null : (years * 12).round();
    final nominal = parseNumber(_nominal.text);

    final flatResult =
        flat != null && flat >= 0 && months != null && months >= 1
        ? (_fromFlat
              ? effectiveRateFromFlat(flat, months)
              : flatRateFromEffective(flat, months))
        : null;

    final nominalResult = nominal != null && nominal >= 0
        ? (_fromNominal
              ? effectiveAnnualRate(nominal, _perYear)
              : nominalFromEffectiveAnnual(nominal, _perYear))
        : null;

    return CalculatorPage(
      title: 'Rate converter',
      children: [
        InputCard(
          title: 'Flat rate and effective rate',
          children: [
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: true, label: Text('Flat → Effective')),
                ButtonSegment(value: false, label: Text('Effective → Flat')),
              ],
              selected: {_fromFlat},
              onSelectionChanged: (value) =>
                  setState(() => _fromFlat = value.first),
            ),
            CalcNumberField(
              controller: _flat,
              label: _fromFlat
                  ? 'Flat rate (% per year)'
                  : 'Effective rate, EIR (% per year)',
              onChanged: _changed,
            ),
            CalcNumberField(
              controller: _term,
              label: 'Loan term (years)',
              decimals: 2,
              onChanged: _changed,
            ),
          ],
        ),
        if (flatResult == null)
          const EnterValuesHint(
            message: 'Enter a rate and the loan term to convert.',
          )
        else ...[
          ResultHero(
            label: _fromFlat ? 'Effective rate (EIR)' : 'Equivalent flat rate',
            value: '${formatPercent(flatResult)} p.a.',
          ),
          const CalcNote(
            'The effective rate is the reducing-balance rate that gives the '
            'same monthly payment as the flat rate, quoted as twelve times '
            'the monthly rate, the way banks show it.',
          ),
        ],
        InputCard(
          title: 'Compound interest rate',
          children: [
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: true, label: Text('Nominal → Annual')),
                ButtonSegment(value: false, label: Text('Annual → Nominal')),
              ],
              selected: {_fromNominal},
              onSelectionChanged: (value) =>
                  setState(() => _fromNominal = value.first),
            ),
            CalcNumberField(
              controller: _nominal,
              label: _fromNominal
                  ? 'Nominal rate (% per year)'
                  : 'Effective annual rate (% per year)',
              onChanged: _changed,
            ),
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
          ],
        ),
        if (nominalResult == null)
          const EnterValuesHint(message: 'Enter a rate to convert.')
        else
          ResultHero(
            label: _fromNominal
                ? 'Effective annual rate'
                : 'Nominal rate to quote',
            value: '${formatPercent(nominalResult)} p.a.',
          ),
      ],
    );
  }
}
