import 'package:finance_planner/core/money/money.dart';
import 'package:finance_planner/core/widgets/app_card.dart';
import 'package:finance_planner/core/widgets/picker_field.dart';
import 'package:finance_planner/features/calculators/domain/finance_math.dart';
import 'package:finance_planner/features/calculators/presentation/calculator_widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Which loan the screen is set up for.
enum LoanKind {
  personal('Loan calculator', 'Loan amount', LoanMethod.reducing),
  mortgage('Mortgage calculator', 'Property price', LoanMethod.reducing),
  car('Car loan calculator', 'Car price', LoanMethod.flat);

  const LoanKind(this.title, this.amountLabel, this.defaultMethod);
  final String title;
  final String amountLabel;
  final LoanMethod defaultMethod;

  bool get hasDownPayment => this != personal;
  bool get hasExtra => this == mortgage;
  bool get choosesMethod => this != mortgage;
}

/// One screen for the personal loan, mortgage and car loan calculators.
class LoanCalculatorScreen extends ConsumerStatefulWidget {
  const LoanCalculatorScreen({required this.kind, super.key});

  final LoanKind kind;

  @override
  ConsumerState<LoanCalculatorScreen> createState() =>
      _LoanCalculatorScreenState();
}

class _LoanCalculatorScreenState extends ConsumerState<LoanCalculatorScreen> {
  final _amount = TextEditingController();
  final _down = TextEditingController();
  final _rate = TextEditingController();
  final _years = TextEditingController();
  final _extra = TextEditingController();
  late LoanMethod _method = widget.kind.defaultMethod;
  bool _downIsPercent = true;

  @override
  void dispose() {
    _amount.dispose();
    _down.dispose();
    _rate.dispose();
    _years.dispose();
    _extra.dispose();
    super.dispose();
  }

  void _changed() => setState(() {});

  @override
  Widget build(BuildContext context) {
    final kind = widget.kind;
    final currency = calculatorCurrency(ref);
    final price = parseAmount(_amount.text, currency);
    final rate = parseNumber(_rate.text);
    final years = parseNumber(_years.text);
    final months = years == null ? null : (years * 12).round();

    int? down = 0;
    if (kind.hasDownPayment && _down.text.trim().isNotEmpty) {
      if (_downIsPercent) {
        final percent = parseNumber(_down.text);
        down = percent == null || price == null || percent < 0 || percent > 100
            ? null
            : (price * percent / 100).round();
      } else {
        down = parseAmount(_down.text, currency);
      }
    }
    final extra = kind.hasExtra && _extra.text.trim().isNotEmpty
        ? parseAmount(_extra.text, currency)
        : 0;

    final loanAmount = price != null && down != null ? price - down : null;
    final inputs =
        price != null &&
            down != null &&
            price - down > 0 &&
            rate != null &&
            rate >= 0 &&
            months != null &&
            months >= 1 &&
            months <= 600 &&
            extra != null
        ? (price, down, price - down, rate, months, extra)
        : null;

    return CalculatorPage(
      title: kind.title,
      children: [
        InputCard(
          children: [
            CalcAmountField(
              controller: _amount,
              label: kind.amountLabel,
              currency: currency,
              onChanged: _changed,
            ),
            if (kind.hasDownPayment) ...[
              CalcNumberField(
                controller: _down,
                label: _downIsPercent
                    ? 'Down payment (% of price)'
                    : 'Down payment ($currency)',
                decimals: _downIsPercent ? 2 : currencyExponent(currency),
                onChanged: _changed,
              ),
              SegmentedButton<bool>(
                segments: [
                  const ButtonSegment(value: true, label: Text('Percent')),
                  ButtonSegment(
                    value: false,
                    label: Text('Amount ($currency)'),
                  ),
                ],
                selected: {_downIsPercent},
                onSelectionChanged: (value) =>
                    setState(() => _downIsPercent = value.first),
              ),
            ],
            if (kind.choosesMethod)
              PickerField<LoanMethod>(
                label: 'Rate type',
                value: _method,
                options: [
                  for (final m in LoanMethod.values)
                    PickerOption(
                      value: m,
                      label: m.label,
                      icon: m == LoanMethod.flat
                          ? Icons.horizontal_rule
                          : Icons.trending_down,
                      color: const Color(0xFF3B82F6),
                    ),
                ],
                onChanged: (value) =>
                    setState(() => _method = value ?? _method),
              ),
            CalcNumberField(
              controller: _rate,
              label: _method == LoanMethod.flat
                  ? 'Flat rate (% per year)'
                  : 'Interest rate (% per year)',
              onChanged: _changed,
            ),
            CalcNumberField(
              controller: _years,
              label: 'Term (years)',
              decimals: 2,
              onChanged: _changed,
            ),
            if (kind.hasExtra)
              CalcAmountField(
                controller: _extra,
                label: 'Extra paid every month (optional)',
                currency: currency,
                helper: 'See how much sooner and cheaper it gets',
                onChanged: _changed,
              ),
          ],
        ),
        if (inputs == null)
          EnterValuesHint(
            message: loanAmount != null && loanAmount <= 0
                ? 'The down payment covers the whole price, so there is '
                      'nothing to borrow.'
                : 'Enter the amount, rate and term to see the payments.',
          )
        else
          ..._results(currency, inputs),
      ],
    );
  }

  List<Widget> _results(
    String currency,
    (int, int, int, double, int, int) inputs,
  ) {
    final (price, down, loanAmount, rate, months, extra) = inputs;
    final kind = widget.kind;
    final method = kind.choosesMethod ? _method : LoanMethod.reducing;
    final loan = calculateLoan(
      principalMinor: loanAmount,
      ratePa: rate,
      months: months,
      method: method,
      extraMonthlyMinor: extra,
    );
    final baseline = extra > 0
        ? calculateLoan(
            principalMinor: loanAmount,
            ratePa: rate,
            months: months,
            method: method,
          )
        : null;
    final years = loanYears(loan.rows);

    return [
      ResultHero(
        label: extra > 0 ? 'Monthly payment (with extra)' : 'Monthly payment',
        value: formatMoney(loan.monthlyMinor, currency),
        caption: 'For ${formatDuration(loan.payments)}',
      ),
      ResultRows(
        rows: [
          if (kind.hasDownPayment) ...[
            (kind.amountLabel, formatMoney(price, currency)),
            ('Down payment', formatMoney(down, currency)),
          ],
          ('Amount borrowed', formatMoney(loanAmount, currency)),
          ('Total interest', formatMoney(loan.totalInterestMinor, currency)),
          ('Total to repay', formatMoney(loan.totalPaidMinor, currency)),
          if (kind.hasDownPayment)
            (
              'Total cost with down payment',
              formatMoney(loan.totalPaidMinor + down, currency),
            ),
          if (method == LoanMethod.flat)
            (
              'Equivalent effective rate',
              '${formatPercent(loan.effectiveRatePa)} p.a.',
            ),
        ],
      ),
      if (baseline != null)
        ResultRows(
          title: 'With the extra payment',
          rows: [
            ('Paid off in', formatDuration(loan.payments)),
            ('Sooner by', formatDuration(baseline.payments - loan.payments)),
            (
              'Interest saved',
              formatMoney(
                baseline.totalInterestMinor - loan.totalInterestMinor,
                currency,
              ),
            ),
          ],
        ),
      if (method == LoanMethod.flat)
        const CalcNote(
          'A flat rate charges interest on the full amount for the whole '
          'term. The effective rate shows what it costs compared with a '
          'reducing-balance loan.',
        ),
      AppCard(
        padding: EdgeInsets.zero,
        child: ExpansionTile(
          shape: const Border(),
          collapsedShape: const Border(),
          title: const Text('Year-by-year schedule'),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: Column(
                children: [
                  for (final y in years)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Row(
                        children: [
                          SizedBox(width: 56, child: Text('Year ${y.year}')),
                          Expanded(
                            child: Text(
                              'Interest ${formatMoney(y.interestMinor, currency)}'
                              '\nPrincipal ${formatMoney(y.principalMinor, currency)}',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ),
                          Text(
                            'Owed ${formatMoney(y.balanceMinor, currency)}',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    ];
  }
}
