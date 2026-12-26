import 'package:finance_planner/core/theme/app_theme.dart';
import 'package:finance_planner/core/theme/appearance_settings.dart';
import 'package:finance_planner/core/widgets/date_field.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Future<void> _pump(WidgetTester tester, Widget child) => tester.pumpWidget(
  MaterialApp(
    theme: AppTheme.build(const AppearanceSettings(), Brightness.light),
    home: Scaffold(
      body: Padding(padding: const EdgeInsets.all(16), child: child),
    ),
  ),
);

void main() {
  testWidgets('shows the label and the date and reports taps', (tester) async {
    var taps = 0;
    await _pump(
      tester,
      DateField(
        label: 'Paid on',
        value: DateTime(2026, 12, 25),
        onTap: () => taps++,
      ),
    );
    expect(find.text('Paid on'), findsOneWidget);
    expect(find.textContaining('25'), findsOneWidget);
    await tester.tap(find.byType(DateField));
    expect(taps, 1);
  });

  testWidgets('shows the placeholder and an error when there is no date', (
    tester,
  ) async {
    await _pump(
      tester,
      DateField(
        label: 'Ends',
        value: null,
        placeholder: 'Choose a date',
        errorText: 'Choose the end date',
        onTap: () {},
      ),
    );
    expect(find.text('Choose a date'), findsOneWidget);
    expect(find.text('Choose the end date'), findsOneWidget);
  });

  testWidgets('a clear button removes the date', (tester) async {
    var cleared = 0;
    await _pump(
      tester,
      DateField(
        label: 'Document date',
        value: DateTime(2026, 12, 1),
        onTap: () {},
        onClear: () => cleared++,
      ),
    );
    await tester.tap(find.byTooltip('Clear date'));
    expect(cleared, 1);
  });
}
