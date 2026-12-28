import 'package:finance_planner/core/theme/app_theme.dart';
import 'package:finance_planner/core/theme/appearance_settings.dart';
import 'package:finance_planner/core/widgets/amount_field.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Future<TextEditingController> _pump(
  WidgetTester tester, {
  String text = '',
  int decimals = 2,
  bool trimZeros = false,
  List<String>? changes,
}) async {
  final controller = TextEditingController(text: text);
  addTearDown(controller.dispose);
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.build(const AppearanceSettings(), Brightness.light),
      home: Scaffold(
        body: AmountField(
          controller: controller,
          decimals: decimals,
          trimZeros: trimZeros,
          onChanged: changes?.add,
          decoration: const InputDecoration(labelText: 'Amount'),
        ),
      ),
    ),
  );
  return controller;
}

Future<void> _enter(WidgetTester tester, String text) async {
  await tester.enterText(find.byType(TextField), text);
  await tester.testTextInput.receiveAction(TextInputAction.done);
  await tester.pump();
}

void main() {
  testWidgets('Enter works a formula out and replaces the text', (
    tester,
  ) async {
    final changes = <String>[];
    final controller = await _pump(tester, changes: changes);
    await _enter(tester, '12.50+3*2');
    expect(controller.text, '18.50');
    expect(changes.last, '18.50');
  });

  testWidgets('text that is not a formula is left alone', (tester) async {
    final controller = await _pump(tester);
    await _enter(tester, 'G+1');
    expect(controller.text, 'G+1');
    await _enter(tester, '5+');
    expect(controller.text, '5+');
    await _enter(tester, '1/0');
    expect(controller.text, '1/0');
  });

  testWidgets('a plain number is tidied to the currency decimals', (
    tester,
  ) async {
    final controller = await _pump(tester);
    await _enter(tester, '42');
    expect(controller.text, '42.00');
  });

  testWidgets('decimals follow the currency', (tester) async {
    final controller = await _pump(tester, decimals: 0);
    await _enter(tester, '10/3');
    expect(controller.text, '3');
  });

  testWidgets('trimZeros drops trailing zeros', (tester) async {
    final controller = await _pump(tester, decimals: 3, trimZeros: true);
    await _enter(tester, '10/4');
    expect(controller.text, '2.5');
    await _enter(tester, '2*3');
    expect(controller.text, '6');
  });

  testWidgets('the calculator button switches the keyboard', (tester) async {
    await _pump(tester);
    TextField field() => tester.widget<TextField>(find.byType(TextField));
    expect(field().keyboardType.index, isNot(TextInputType.text.index));
    await tester.tap(find.byIcon(Icons.calculate_outlined));
    await tester.pump();
    expect(field().keyboardType, TextInputType.text);
    await tester.tap(find.byIcon(Icons.dialpad));
    await tester.pump();
    expect(field().keyboardType, isNot(TextInputType.text));
  });
}
