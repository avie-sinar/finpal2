import 'package:finance_planner/app/router/app_nav_bar.dart';
import 'package:finance_planner/core/theme/app_theme.dart';
import 'package:finance_planner/core/theme/appearance_controller.dart';
import 'package:finance_planner/core/theme/appearance_settings.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _items = [
  NavItemData(
    icon: Icons.home_outlined,
    selectedIcon: Icons.home,
    label: 'Home',
  ),
  NavItemData(
    icon: Icons.event_repeat_outlined,
    selectedIcon: Icons.event_repeat,
    label: 'Commitments',
  ),
  NavItemData(
    icon: Icons.more_horiz,
    selectedIcon: Icons.more_horiz,
    label: 'More',
  ),
];

Future<ValueNotifier<int>> _open(
  WidgetTester tester, {
  double width = 240,
  NavLabelStyle labels = NavLabelStyle.always,
}) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final selected = ValueNotifier<int>(0);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        appearanceProvider.overrideWith(
          () => _Fixed(AppearanceSettings(navLabels: labels)),
        ),
      ],
      child: MaterialApp(
        theme: AppTheme.build(const AppearanceSettings(), Brightness.light),
        home: Scaffold(
          bottomNavigationBar: Center(
            child: SizedBox(
              width: width,
              child: ValueListenableBuilder<int>(
                valueListenable: selected,
                builder: (context, index, _) => AppNavBar(
                  items: _items,
                  selectedIndex: index,
                  onSelected: (i) => selected.value = i,
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  return selected;
}

class _Fixed extends AppearanceController {
  _Fixed(this._settings);
  final AppearanceSettings _settings;

  @override
  AppearanceSettings build() => _settings;
}

void main() {
  testWidgets('a long label does not push its tab out of line', (tester) async {
    await _open(tester);
    final tops = [
      for (final icon in [
        Icons.home,
        Icons.event_repeat_outlined,
        Icons.more_horiz,
      ])
        tester.getTopLeft(find.byIcon(icon)).dy,
    ];
    expect(tops[1], tops[0]);
    expect(tops[2], tops[0]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('tapping a tab selects it and swaps to its filled icon', (
    tester,
  ) async {
    final selected = await _open(tester);
    expect(find.byIcon(Icons.event_repeat_outlined), findsOneWidget);
    await tester.tap(find.text('Commitments'));
    await tester.pump();
    expect(selected.value, 1);
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.event_repeat), findsOneWidget);
  });

  testWidgets('the accent bar shows only on the selected tab', (tester) async {
    final selected = await _open(tester);
    double barWidth(int tab) => tester
        .getSize(
          find.descendant(
            of: find.byType(AppNavButton).at(tab),
            matching: find.byKey(const ValueKey('nav-accent-bar')),
          ),
        )
        .width;
    expect(barWidth(0), 28);
    expect(barWidth(1), 0);
    selected.value = 1;
    await tester.pumpAndSettle();
    expect(barWidth(0), 0);
    expect(barWidth(1), 28);
  });

  testWidgets('labels can be hidden', (tester) async {
    await _open(tester, labels: NavLabelStyle.hidden);
    expect(find.text('Home'), findsNothing);
  });

  testWidgets('labels can show only on the selected tab', (tester) async {
    await _open(tester, labels: NavLabelStyle.selectedOnly);
    expect(find.text('Home'), findsOneWidget);
    expect(find.text('Commitments'), findsNothing);
  });
}
