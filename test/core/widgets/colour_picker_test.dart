import 'package:finance_planner/core/theme/app_theme.dart';
import 'package:finance_planner/core/theme/appearance_settings.dart';
import 'package:finance_planner/core/widgets/colour_picker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Future<void> _pump(WidgetTester tester, ValueChanged<int?> onResult) async {
  tester.view.physicalSize = const Size(800, 2000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.build(const AppearanceSettings(), Brightness.light),
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () async =>
                onResult(await showColourPicker(context, initial: 0xFF1B8A5A)),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('starts on the given colour and returns it', (tester) async {
    int? result;
    await _pump(tester, (v) => result = v);
    expect(find.text('#1B8A5A'), findsOneWidget);
    await tester.tap(find.text('Use this colour'));
    await tester.pumpAndSettle();
    expect(result, 0xFF1B8A5A);
  });

  testWidgets('a swatch changes the colour', (tester) async {
    int? result;
    await _pump(tester, (v) => result = v);
    await tester.tap(find.bySemanticsLabel('Colour #C62828'));
    await tester.pumpAndSettle();
    expect(find.text('#C62828'), findsWidgets);
    await tester.tap(find.text('Use this colour'));
    await tester.pumpAndSettle();
    expect(result, 0xFFC62828);
  });

  testWidgets('dragging a slider changes the colour', (tester) async {
    int? result;
    await _pump(tester, (v) => result = v);
    await tester.drag(find.byType(Slider).first, const Offset(200, 0));
    await tester.pumpAndSettle();
    expect(find.text('#1B8A5A'), findsNothing);
    await tester.tap(find.text('Use this colour'));
    await tester.pumpAndSettle();
    expect(result, isNot(0xFF1B8A5A));
    expect(result, isNotNull);
  });

  testWidgets('cancel returns nothing', (tester) async {
    int? result = 1;
    await _pump(tester, (v) => result = v);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(result, isNull);
  });
}
