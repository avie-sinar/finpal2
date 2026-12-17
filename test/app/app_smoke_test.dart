import 'package:finance_planner/app/app.dart';
import 'package:finance_planner/app/startup_gate.dart';
import 'package:finance_planner/core/theme/appearance_controller.dart';
import 'package:finance_planner/core/theme/appearance_settings.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<ProviderContainer> _pumpApp(WidgetTester tester) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        // The database itself is covered by app_database_test.dart; opening
        // a real one inside FakeAsync would hang the widget test.
        databaseReadyProvider.overrideWith((ref) async {}),
      ],
      child: const FinancePlannerApp(),
    ),
  );
  await tester.pumpAndSettle();
  return ProviderScope.containerOf(
    tester.element(find.byType(FinancePlannerApp)),
  );
}

void main() {
  testWidgets('starts on the dashboard with five navigation destinations',
      (tester) async {
    await _pumpApp(tester);
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.byType(NavigationDestination), findsNWidgets(5));
    expect(find.text('Dashboard'), findsWidgets);
  });

  testWidgets('quick actions open from the add button', (tester) async {
    await _pumpApp(tester);
    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
    expect(find.text('Add transaction'), findsOneWidget);
    expect(find.text('Scan receipt'), findsOneWidget);
    expect(find.text('Add commitment'), findsOneWidget);
  });

  testWidgets('choosing dark mode in Appearance applies and persists it',
      (tester) async {
    final container = await _pumpApp(tester);

    await tester.tap(find.text('More'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Appearance'));
    await tester.pumpAndSettle();
    expect(find.text('Preview'), findsOneWidget);

    await tester.tap(find.text('Dark'));
    await tester.pumpAndSettle();
    // The hex TextField has its own horizontal Scrollable, so name the
    // page's vertical one explicitly (the first Scrollable in the tree).
    await tester.scrollUntilVisible(
      find.text('Apply'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();

    expect(container.read(appearanceProvider).mode, ThemeModeSetting.dark);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(appearancePrefsKey), contains('"mode":"dark"'));
  });
}
