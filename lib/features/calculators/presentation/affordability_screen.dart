import 'package:finance_planner/features/calculators/domain/planning_math.dart';
import 'package:finance_planner/features/calculators/presentation/calculator_widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// How much a person can borrow for a given income and existing debts, or
/// the debt service ratio (DSR) a loan would give.
class AffordabilityScreen extends ConsumerStatefulWidget {
  const AffordabilityScreen({super.key});

  @override
  ConsumerState<AffordabilityScreen> createState() =>
      _AffordabilityScreenState();
}

class _AffordabilityScreenState extends ConsumerState<AffordabilityScreen> {
  final _income = TextEditingController();
  final _commitments = TextEditingController();
  final _limit = TextEditingController(text: '70');
  final _rate = TextEditingController();
  final _years = TextEditingController();
  final _instalment = TextEditingController();
  bool _findLoan = true;

  @override
  void dispose() {
    _income.dispose();
    _commitments.dispose();
    _limit.dispose();
    _rate.dispose();
    _years.dispose();
    _instalment.dispose();
    super.dispose();
  }

  void _changed() => setState(() {});

  @override
  Widget build(BuildContext context) {
    final currency = calculatorCurrency(ref);
    final income = parseAmount(_income.text, currency);
    final commitments = _commitments.text.trim().isEmpty
        ? 0
        : parseAmount(_commitments.text, currency);
    final limit = parseNumber(_limit.text);
    final rate = parseNumber(_rate.text);
    final years = parseNumber(_years.text);
    final months = years == null ? null : (years * 12).round();
    final instalment = parseAmount(_instalment.text, currency);

    return CalculatorPage(
      title: 'Loan affordability (DSR)',
      children: [
        SegmentedButton<bool>(
          segments: const [
            ButtonSegment(value: true, label: Text('How much can I borrow')),
            ButtonSegment(value: false, label: Text('Check my DSR')),
          ],
          selected: {_findLoan},
          onSelectionChanged: (value) =>
              setState(() => _findLoan = value.first),
        ),
        InputCard(
          children: [
            CalcAmountField(
              controller: _income,
              label: 'Monthly income',
              currency: currency,
              helper:
                  'Most banks use income after EPF, tax and other '
                  'deductions; some use gross',
              onChanged: _changed,
            ),
            CalcAmountField(
              controller: _commitments,
              label: 'Debt payments each month now',
              currency: currency,
              helper:
                  'Loans, hire purchase, cards (banks often count 5% of '
                  'a card limit)',
              onChanged: _changed,
            ),
            if (_findLoan) ...[
              CalcNumberField(
                controller: _limit,
                label: 'Highest DSR you want (%)',
                helper: 'Banks often accept up to about 60 to 70%',
                onChanged: _changed,
              ),
              CalcNumberField(
                controller: _rate,
                label: 'Interest rate (% per year)',
                onChanged: _changed,
              ),
              CalcNumberField(
                controller: _years,
                label: 'Term (years)',
                decimals: 2,
                onChanged: _changed,
              ),
            ] else
              CalcAmountField(
                controller: _instalment,
                label: 'Monthly payment of the new loan',
                currency: currency,
                onChanged: _changed,
              ),
          ],
        ),
        ..._result(
          currency,
          income,
          commitments,
          limit,
          rate,
          months,
          instalment,
        ),
        const CalcNote(
          'An estimate. Each bank sets its own limit and decides which '
          'income and debts it counts.',
        ),
      ],
    );
  }

  List<Widget> _result(
    String currency,
    int? income,
    int? commitments,
    double? limit,
    double? rate,
    int? months,
    int? instalment,
  ) {
    if (income == null || income <= 0 || commitments == null) {
      return const [EnterValuesHint(message: 'Enter your monthly income.')];
    }
    if (!_findLoan) {
      if (instalment == null || instalment <= 0) {
        return const [
          EnterValuesHint(message: 'Enter the monthly payment of the loan.'),
        ];
      }
      final before = debtServiceRatio(
        incomeMinor: income,
        commitmentsMinor: commitments,
      );
      final after = debtServiceRatio(
        incomeMinor: income,
        commitmentsMinor: commitments + instalment,
      );
      return [
        ResultHero(
          label: 'DSR with this loan',
          value: formatPercent(after, places: 1),
          caption: 'Now: ${formatPercent(before, places: 1)}',
        ),
        ResultRows(
          rows: [
            ('Income', formatMoney(income, currency)),
            (
              'Debt payments with the loan',
              formatMoney(commitments + instalment, currency),
            ),
            (
              'Left after debt payments',
              formatMoney(income - commitments - instalment, currency),
            ),
          ],
        ),
      ];
    }
    if (limit == null ||
        limit <= 0 ||
        limit > 100 ||
        rate == null ||
        rate < 0 ||
        months == null ||
        months < 1 ||
        months > 600) {
      return const [
        EnterValuesHint(
          message: 'Enter the DSR limit, interest rate and term.',
        ),
      ];
    }
    final room = maxNewInstalmentMinor(
      incomeMinor: income,
      commitmentsMinor: commitments,
      maxDsrPct: limit,
    );
    final loan = maxLoanForInstalment(
      instalmentMinor: room,
      ratePa: rate,
      months: months,
    );
    return [
      ResultHero(
        label: 'You could borrow about',
        value: formatMoney(loan, currency),
        caption: room == 0
            ? 'Your debts already use up the limit'
            : 'With ${formatMoney(room, currency)} a month for '
                  '${formatDuration(months)}',
      ),
      ResultRows(
        rows: [
          (
            'Most you can pay each month',
            formatMoney(income * limit ~/ 100, currency),
          ),
          ('Debt payments now', formatMoney(commitments, currency)),
          ('Room for a new loan', formatMoney(room, currency)),
        ],
      ),
    ];
  }
}
