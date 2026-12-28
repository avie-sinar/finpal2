import 'package:finance_planner/core/theme/app_theme.dart';
import 'package:finance_planner/core/theme/appearance_settings.dart';
import 'package:finance_planner/features/calculators/presentation/affordability_screen.dart';
import 'package:finance_planner/features/calculators/presentation/calculators_screen.dart';
import 'package:finance_planner/features/calculators/presentation/epf_calculator_screen.dart';
import 'package:finance_planner/features/calculators/presentation/inflation_screen.dart';
import 'package:finance_planner/features/calculators/presentation/interest_calculator_screen.dart';
import 'package:finance_planner/features/calculators/presentation/loan_calculator_screen.dart';
import 'package:finance_planner/features/calculators/presentation/property_costs_screen.dart';
import 'package:finance_planner/features/calculators/presentation/rate_converter_screen.dart';
import 'package:finance_planner/features/calculators/presentation/savings_goal_screen.dart';
import 'package:finance_planner/features/foundation/data/profile_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

final ThemeData _theme = AppTheme.build(
  const AppearanceSettings(),
  Brightness.light,
);

Future<void> _pump(WidgetTester tester, Widget screen) async {
  tester.view.physicalSize = const Size(800, 3200);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [defaultCurrencyProvider.overrideWith((ref) async => 'MYR')],
      child: MaterialApp(theme: _theme, home: screen),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _type(WidgetTester tester, String label, String text) async {
  await tester.enterText(find.widgetWithText(TextField, label), text);
  await tester.pump();
}

void main() {
  testWidgets('the list shows every calculator', (tester) async {
    await _pump(tester, const CalculatorsScreen());
    for (final title in [
      'Interest calculator',
      'Rate converter',
      'Loan calculator',
      'Mortgage calculator',
      'Car loan calculator',
      'EPF calculator',
      'Savings goal',
      'Home buying costs',
      'Loan affordability (DSR)',
      'Inflation calculator',
    ]) {
      expect(find.text(title), findsOneWidget);
    }
  });

  testWidgets('simple interest works out the interest', (tester) async {
    await _pump(tester, const InterestCalculatorScreen());
    expect(find.text('Interest earned'), findsNothing);
    await _type(tester, 'Amount (MYR)', '10000');
    await _type(tester, 'Interest rate (% per year)', '5');
    await _type(tester, 'Period (years)', '3');
    expect(find.text('Interest earned'), findsOneWidget);
    expect(find.text('RM 1,500.00'), findsWidgets);
  });

  testWidgets('compound interest shows the balance', (tester) async {
    await _pump(tester, const InterestCalculatorScreen());
    await tester.tap(find.text('Compound'));
    await tester.pumpAndSettle();
    await _type(tester, 'Starting amount (MYR)', '1000');
    await _type(tester, 'Interest rate (% per year)', '10');
    await _type(tester, 'Period (years)', '2');
    expect(find.text('Balance at the end'), findsOneWidget);
    expect(find.text('Year 2'), findsOneWidget);
  });

  testWidgets('loan calculator gives the monthly payment', (tester) async {
    await _pump(tester, const LoanCalculatorScreen(kind: LoanKind.personal));
    await _type(tester, 'Loan amount (MYR)', '100000');
    await _type(tester, 'Interest rate (% per year)', '4.5');
    await _type(tester, 'Term (years)', '30');
    expect(find.text('RM 506.69'), findsOneWidget);
  });

  testWidgets('a loan with no amount shows the hint', (tester) async {
    await _pump(tester, const LoanCalculatorScreen(kind: LoanKind.personal));
    expect(find.text('Monthly payment'), findsNothing);
    expect(
      find.text('Enter the amount, rate and term to see the payments.'),
      findsOneWidget,
    );
  });

  testWidgets('car loan is flat by default and shows the effective rate', (
    tester,
  ) async {
    await _pump(tester, const LoanCalculatorScreen(kind: LoanKind.car));
    await _type(tester, 'Car price (MYR)', '100000');
    await _type(tester, 'Flat rate (% per year)', '3');
    await _type(tester, 'Term (years)', '5');
    expect(find.text('RM 1,916.67'), findsOneWidget);
    expect(find.text('Equivalent effective rate'), findsOneWidget);
    expect(find.text('5.64% p.a.'), findsOneWidget);
  });

  testWidgets('a down payment that covers the price borrows nothing', (
    tester,
  ) async {
    await _pump(tester, const LoanCalculatorScreen(kind: LoanKind.mortgage));
    await _type(tester, 'Property price (MYR)', '500000');
    await _type(tester, 'Down payment (% of price)', '100');
    await _type(tester, 'Interest rate (% per year)', '4');
    await _type(tester, 'Term (years)', '30');
    expect(
      find.text(
        'The down payment covers the whole price, so there is nothing to '
        'borrow.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('mortgage extra payment shows the saving', (tester) async {
    await _pump(tester, const LoanCalculatorScreen(kind: LoanKind.mortgage));
    await _type(tester, 'Property price (MYR)', '500000');
    await _type(tester, 'Down payment (% of price)', '10');
    await _type(tester, 'Interest rate (% per year)', '4');
    await _type(tester, 'Term (years)', '30');
    await _type(tester, 'Extra paid every month (optional) (MYR)', '500');
    expect(find.text('With the extra payment'), findsOneWidget);
    expect(find.text('Interest saved'), findsOneWidget);
  });

  testWidgets('rate converter converts flat to effective', (tester) async {
    await _pump(tester, const RateConverterScreen());
    await _type(tester, 'Flat rate (% per year)', '3');
    await _type(tester, 'Loan term (years)', '5');
    expect(find.text('Effective rate (EIR)'), findsOneWidget);
    expect(find.text('5.64% p.a.'), findsOneWidget);
  });

  testWidgets('EPF contribution for a RM4,000 wage', (tester) async {
    await _pump(tester, const EpfCalculatorScreen());
    await _type(tester, 'Monthly wage (MYR)', '4000');
    expect(find.text('Monthly EPF contribution'), findsOneWidget);
    expect(find.text('RM 960.00'), findsWidgets);
    expect(find.text('RM 440.00'), findsOneWidget);
    expect(find.text('RM 520.00'), findsOneWidget);
  });

  testWidgets('EPF projection needs an age', (tester) async {
    await _pump(tester, const EpfCalculatorScreen());
    await _type(tester, 'Monthly wage (MYR)', '4000');
    expect(find.textContaining('Estimated savings at'), findsNothing);
    await _type(tester, 'Your age', '45');
    expect(find.text('Estimated savings at 55'), findsOneWidget);
  });

  testWidgets('savings goal finds the monthly amount', (tester) async {
    await _pump(tester, const SavingsGoalScreen());
    await _type(tester, 'Goal (MYR)', '12000');
    await _type(tester, 'Time to reach it (years)', '1');
    expect(find.text('Save each month'), findsOneWidget);
    expect(find.text('RM 1,000.00'), findsWidgets);
  });

  testWidgets('savings goal finds how long it takes', (tester) async {
    await _pump(tester, const SavingsGoalScreen());
    await tester.tap(find.text('How long'));
    await tester.pumpAndSettle();
    await _type(tester, 'Goal (MYR)', '12000');
    await _type(tester, 'Saved each month (MYR)', '1000');
    expect(find.text('Time to reach the goal'), findsOneWidget);
    expect(find.text('1 year'), findsOneWidget);
  });

  testWidgets('affordability finds the room for a new loan', (tester) async {
    await _pump(tester, const AffordabilityScreen());
    await _type(tester, 'Monthly income (MYR)', '5000');
    await _type(tester, 'Debt payments each month now (MYR)', '1000');
    await _type(tester, 'Interest rate (% per year)', '4.5');
    await _type(tester, 'Term (years)', '30');
    expect(find.text('You could borrow about'), findsOneWidget);
    expect(find.text('RM 2,500.00'), findsWidgets);
  });

  testWidgets('affordability can check the DSR of a loan', (tester) async {
    await _pump(tester, const AffordabilityScreen());
    await tester.tap(find.text('Check my DSR'));
    await tester.pumpAndSettle();
    await _type(tester, 'Monthly income (MYR)', '4000');
    await _type(tester, 'Debt payments each month now (MYR)', '1000');
    await _type(tester, 'Monthly payment of the new loan (MYR)', '600');
    expect(find.text('DSR with this loan'), findsOneWidget);
    expect(find.text('40.0%'), findsOneWidget);
  });

  testWidgets('inflation shows the future cost', (tester) async {
    await _pump(tester, const InflationScreen());
    await _type(tester, 'Amount today (MYR)', '1000');
    await _type(tester, 'Years from now', '10');
    expect(find.text('RM 1,343.92'), findsOneWidget);
  });

  testWidgets('home buying costs add up', (tester) async {
    await _pump(tester, const PropertyCostsScreen());
    await _type(tester, 'Property price (MYR)', '500000');
    expect(find.text('RM 24,085.00'), findsWidgets);
    expect(find.text('RM 11,260.00'), findsOneWidget);
    expect(find.text('RM 9,000.00'), findsWidgets);
  });
}
