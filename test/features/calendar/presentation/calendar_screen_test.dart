import 'package:finance_planner/core/money/money.dart';
import 'package:finance_planner/core/theme/app_theme.dart';
import 'package:finance_planner/core/theme/appearance_settings.dart';
import 'package:finance_planner/features/calendar/data/calendar_repository.dart';
import 'package:finance_planner/features/calendar/domain/calendar_models.dart';
import 'package:finance_planner/features/calendar/presentation/calendar_screen.dart';
import 'package:finance_planner/features/commitments/domain/schedule_status.dart';
import 'package:finance_planner/features/transactions/domain/ledger_transaction.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

final ThemeData _theme = AppTheme.build(
  const AppearanceSettings(),
  Brightness.light,
);

final _today = DateTime(2026, 12, 20);

final _events = <CalendarEvent>[
  CalendarEvent(
    kind: CalendarEventKind.commitmentDue,
    id: 's1',
    refId: 'c1',
    date: DateTime(2026, 12, 20),
    title: 'Electricity',
    amount: const Money(15000, currencyCode: 'MYR'),
    status: ScheduleStatus.upcoming,
  ),
  CalendarEvent(
    kind: CalendarEventKind.incomeExpected,
    id: 's2',
    refId: 'i1',
    date: DateTime(2026, 12, 20),
    title: 'Salary',
    amount: const Money(500000, currencyCode: 'MYR'),
    status: ScheduleStatus.upcoming,
  ),
  CalendarEvent(
    kind: CalendarEventKind.transaction,
    id: 't1',
    refId: 't1',
    date: DateTime(2026, 12, 20),
    title: 'Lunch',
    amount: const Money(1200, currencyCode: 'MYR'),
    txType: TxType.expense,
    categoryName: 'Food',
  ),
  CalendarEvent(
    kind: CalendarEventKind.transaction,
    id: 't2',
    refId: 't2',
    date: DateTime(2026, 12, 21),
    title: 'Taxi',
    amount: const Money(2500, currencyCode: 'MYR'),
    txType: TxType.expense,
  ),
];

Future<void> _pump(WidgetTester tester) async {
  tester.view.physicalSize = const Size(800, 2000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        calendarEventsProvider.overrideWith(
          (ref, month) => Stream.value(_events),
        ),
      ],
      child: MaterialApp(
        theme: _theme,
        home: CalendarScreen(today: _today),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('shows the month and the selected day items', (tester) async {
    await _pump(tester);
    expect(find.text('Financial calendar'), findsOneWidget);
    expect(find.text('Electricity'), findsOneWidget);
    expect(find.text('Salary'), findsOneWidget);
    expect(find.text('Lunch'), findsOneWidget);
    expect(find.text('Taxi'), findsNothing);
  });

  testWidgets('tapping another day lists its items', (tester) async {
    await _pump(tester);
    await tester.tap(find.text('21').first);
    await tester.pumpAndSettle();
    expect(find.text('Taxi'), findsOneWidget);
    expect(find.text('Electricity'), findsNothing);
  });

  testWidgets('a filter chip hides its track', (tester) async {
    await _pump(tester);
    await tester.tap(find.text('Commitments'));
    await tester.pumpAndSettle();
    expect(find.text('Electricity'), findsNothing);
    expect(find.text('Salary'), findsOneWidget);
  });

  testWidgets('the Today button is disabled on today', (tester) async {
    await _pump(tester);
    final button = tester.widget<IconButton>(
      find.widgetWithIcon(IconButton, Icons.today_outlined),
    );
    expect(button.onPressed, isNull);
  });

  testWidgets('a day with nothing shows an empty message', (tester) async {
    await _pump(tester);
    await tester.tap(find.text('25').first);
    await tester.pumpAndSettle();
    expect(find.text('Nothing on this day'), findsOneWidget);
  });
}
