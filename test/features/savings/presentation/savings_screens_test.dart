import 'package:finance_planner/core/theme/app_theme.dart';
import 'package:finance_planner/core/theme/appearance_settings.dart';
import 'package:finance_planner/features/foundation/data/profile_repository.dart';
import 'package:finance_planner/features/savings/data/savings_repository.dart';
import 'package:finance_planner/features/savings/domain/savings_models.dart';
import 'package:finance_planner/features/savings/presentation/deposit_sheet.dart';
import 'package:finance_planner/features/savings/presentation/goal_detail_screen.dart';
import 'package:finance_planner/features/savings/presentation/goal_editor_screen.dart';
import 'package:finance_planner/features/savings/presentation/savings_goals_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

final ThemeData _theme = AppTheme.build(
  const AppearanceSettings(),
  Brightness.light,
);

GoalSummary _goal({
  int saved = 250000,
  DateTime? date,
  bool archived = false,
}) => GoalSummary(
  id: 'g1',
  name: 'Holiday',
  targetMinor: 1000000,
  currencyCode: 'MYR',
  targetDate: date,
  startMinor: 0,
  returnPct: 0,
  iconKey: 'flight',
  isArchived: archived,
  startedOn: DateTime(2026, 1, 1),
  savedMinor: saved,
);

Future<void> _pump(
  WidgetTester tester,
  Widget screen, {
  List<GoalSummary> goals = const [],
  List<GoalSummary> archived = const [],
  List<GoalDeposit> deposits = const [],
}) async {
  tester.view.physicalSize = const Size(800, 3200);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        defaultCurrencyProvider.overrideWith((ref) async => 'MYR'),
        savingsGoalsProvider.overrideWith((ref) => Stream.value(goals)),
        archivedSavingsGoalsProvider.overrideWith(
          (ref) => Stream.value(archived),
        ),
        savingsGoalProvider('g1').overrideWith(
          (ref) => Stream.value(goals.isEmpty ? null : goals.first),
        ),
        goalDepositsProvider(
          'g1',
        ).overrideWith((ref) => Stream.value(deposits)),
      ],
      child: MaterialApp(theme: _theme, home: screen),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('goals list shows an empty state', (tester) async {
    await _pump(tester, const SavingsGoalsScreen());
    expect(find.text('Save towards something'), findsOneWidget);
    expect(find.text('New goal'), findsOneWidget);
  });

  testWidgets('goals list shows progress for each goal', (tester) async {
    await _pump(
      tester,
      const SavingsGoalsScreen(),
      goals: [_goal()],
      archived: [_goal(archived: true)],
    );
    expect(find.text('Holiday'), findsWidgets);
    expect(find.textContaining('of'), findsWidgets);
    expect(find.text('25%'), findsWidgets);
    expect(find.text('Archived'), findsOneWidget);
  });

  testWidgets('goal detail shows what is left and the history', (tester) async {
    await _pump(
      tester,
      const GoalDetailScreen(goalId: 'g1'),
      goals: [_goal()],
      deposits: [
        GoalDeposit(
          id: 'd1',
          goalId: 'g1',
          amountMinor: 250000,
          date: DateTime(2026, 2, 1),
          note: 'Bonus',
        ),
      ],
    );
    expect(find.text('Add money'), findsOneWidget);
    expect(find.text('Take out'), findsOneWidget);
    expect(find.textContaining('to go'), findsOneWidget);
    expect(find.text('Added'), findsOneWidget);
    expect(find.textContaining('Bonus'), findsOneWidget);
  });

  testWidgets('goal detail says when the goal is gone', (tester) async {
    await _pump(tester, const GoalDetailScreen(goalId: 'g1'));
    expect(find.text('This goal no longer exists.'), findsOneWidget);
  });

  testWidgets('the editor asks for a name and an amount', (tester) async {
    await _pump(tester, const GoalEditorScreen());
    await tester.tap(find.text('Create goal'));
    await tester.pumpAndSettle();
    expect(find.text('Give the goal a name'), findsOneWidget);
    expect(find.text('Enter the amount you are saving for'), findsOneWidget);
  });

  testWidgets('the editor is filled from the calculator', (tester) async {
    await _pump(
      tester,
      const GoalEditorScreen(
        prefill: GoalInput(
          name: '',
          targetMinor: 500000,
          currencyCode: 'MYR',
          startMinor: 100000,
          returnPct: 3,
        ),
      ),
    );
    expect(find.text('5000.00'), findsOneWidget);
    expect(find.text('1000.00'), findsOneWidget);
    expect(find.text('3.0'), findsOneWidget);
  });

  testWidgets('the add money sheet needs an amount', (tester) async {
    await _pump(
      tester,
      Scaffold(body: DepositSheet(goal: _goal(), withdraw: false)),
      goals: [_goal()],
    );
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    expect(find.text('Enter an amount above zero'), findsOneWidget);
  });
}
