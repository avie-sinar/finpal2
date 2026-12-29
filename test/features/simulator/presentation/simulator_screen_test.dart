import 'package:finance_planner/core/theme/app_theme.dart';
import 'package:finance_planner/core/theme/appearance_settings.dart';
import 'package:finance_planner/features/simulator/data/simulator_repository.dart';
import 'package:finance_planner/features/simulator/domain/simulator_engine.dart';
import 'package:finance_planner/features/simulator/domain/simulator_models.dart';
import 'package:finance_planner/features/simulator/presentation/lever_sheet.dart';
import 'package:finance_planner/features/simulator/presentation/simulator_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _baseline = SimBaseline(
  currencyCode: 'MYR',
  monthsOfData: 3,
  incomeMinor: 500000,
  startBalanceMinor: 100000,
  categories: [CategoryAverage(key: 'food', name: 'Food', minor: 150000)],
);

Future<ProviderContainer> _pump(
  WidgetTester tester, {
  SimBaseline baseline = _baseline,
  List<Lever> levers = const [],
  List<SavedScenario> saved = const [],
}) async {
  tester.view.physicalSize = const Size(800, 4000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final container = ProviderContainer(
    overrides: [
      simulatorBaselineProvider.overrideWith((ref) async => baseline),
      savedScenariosProvider.overrideWith((ref) => Stream.value(saved)),
    ],
  );
  addTearDown(container.dispose);
  for (final lever in levers) {
    container.read(simLeversProvider.notifier).add(lever);
  }
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: AppTheme.build(const AppearanceSettings(), Brightness.light),
        home: const SimulatorScreen(),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return container;
}

void main() {
  testWidgets('asks for history when there is none', (tester) async {
    await _pump(
      tester,
      baseline: const SimBaseline(
        currencyCode: 'MYR',
        monthsOfData: 0,
        incomeMinor: 0,
        startBalanceMinor: 0,
        categories: [],
      ),
    );
    expect(find.text('Not enough history yet'), findsOneWidget);
  });

  testWidgets('shows the usual month and an add button', (tester) async {
    await _pump(tester);
    expect(find.textContaining('Your usual month'), findsOneWidget);
    expect(find.text('Add a change'), findsOneWidget);
    expect(find.text('What happens'), findsNothing);
  });

  testWidgets('a change brings the result, summary and table', (tester) async {
    await _pump(
      tester,
      levers: const [
        Lever(
          id: '1',
          kind: LeverKind.spendingCut,
          categoryKey: 'food',
          categoryName: 'Food',
          percent: 20,
        ),
      ],
    );
    expect(find.text('What happens'), findsOneWidget);
    expect(find.textContaining('20% less on Food'), findsOneWidget);
    expect(find.textContaining('You would keep'), findsOneWidget);
    expect(find.text('Without changes'), findsOneWidget);
  });

  testWidgets('a change can be removed', (tester) async {
    await _pump(
      tester,
      levers: const [Lever(id: '1', kind: LeverKind.incomeChange, percent: 10)],
    );
    expect(find.textContaining('Income +10%'), findsOneWidget);
    await tester.tap(find.byTooltip('Remove this change'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Income +10%'), findsNothing);
    expect(find.text('What happens'), findsNothing);
  });

  testWidgets('the sheet checks the percentage', (tester) async {
    await _pump(tester);
    await tester.tap(find.text('Add a change'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    expect(find.text('Enter a percentage between 0 and 100'), findsOneWidget);
  });

  test('summaries read naturally', () {
    final today = DateTime(2026, 12, 15);
    expect(
      leverSummary(
        const Lever(
          id: '1',
          kind: LeverKind.recurring,
          label: 'Car loan',
          amountMinor: 80000,
          fromMonth: 2,
          toMonth: 4,
        ),
        'MYR',
        today: today,
      ),
      'Car loan: RM 800.00 a month, from Feb 2027 to Apr 2027',
    );
    expect(
      leverSummary(
        const Lever(
          id: '2',
          kind: LeverKind.oneOff,
          label: 'Repair',
          amountMinor: -50000,
        ),
        'MYR',
        today: today,
      ),
      'Repair: -RM 500.00 in Jan 2027',
    );
  });

  testWidgets('shows when a goal would be reached', (tester) async {
    await _pump(
      tester,
      baseline: const SimBaseline(
        currencyCode: 'MYR',
        monthsOfData: 3,
        incomeMinor: 500000,
        startBalanceMinor: 0,
        categories: [],
        goals: [
          SimGoal(
            id: 'g1',
            name: 'Holiday',
            remainingMinor: 120000,
            paceMinorPerMonth: 10000,
          ),
        ],
      ),
      levers: const [
        Lever(
          id: '1',
          kind: LeverKind.goalSaving,
          label: 'Holiday',
          refId: 'g1',
          amountMinor: 20000,
        ),
      ],
    );
    expect(find.text('Goals reached'), findsOneWidget);
    expect(find.text('Holiday'), findsWidgets);
    expect(find.textContaining('→'), findsOneWidget);
    expect(goalOutcomes(baseline: _baseline, levers: const []), isEmpty);
  });

  testWidgets('the saved scenarios sheet lists and loads them', (tester) async {
    final container = await _pump(
      tester,
      saved: const [
        SavedScenario(
          id: 's1',
          name: 'Cut food',
          months: 6,
          levers: [Lever(id: 'a', kind: LeverKind.incomeChange, percent: 5)],
        ),
      ],
    );
    await tester.tap(find.byTooltip('Saved scenarios'));
    await tester.pumpAndSettle();
    expect(find.text('Cut food'), findsOneWidget);
    await tester.tap(find.text('Cut food'));
    await tester.pumpAndSettle();
    expect(container.read(simLeversProvider).length, 1);
    expect(container.read(simMonthsProvider), 6);
    expect(find.textContaining('Income +5%'), findsOneWidget);
  });

  testWidgets('the save button appears once there is a change', (tester) async {
    await _pump(tester);
    expect(find.byTooltip('Save this scenario'), findsNothing);
    await _pump(
      tester,
      levers: const [Lever(id: '1', kind: LeverKind.incomeChange, percent: 5)],
    );
    expect(find.byTooltip('Save this scenario'), findsOneWidget);
  });

  testWidgets('the save dialog opens and closes cleanly', (tester) async {
    await _pump(
      tester,
      levers: const [Lever(id: '1', kind: LeverKind.incomeChange, percent: 5)],
    );
    await tester.tap(find.byTooltip('Save this scenario'));
    await tester.pumpAndSettle();
    expect(find.text('Save this scenario'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, 'My plan');
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Save this scenario'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
