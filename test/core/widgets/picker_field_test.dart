import 'package:finance_planner/core/theme/app_theme.dart';
import 'package:finance_planner/core/theme/appearance_settings.dart';
import 'package:finance_planner/core/widgets/payment_method_field.dart';
import 'package:finance_planner/core/widgets/picker_field.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Future<void> _pump(WidgetTester tester, Widget child) async {
  tester.view.physicalSize = const Size(800, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.build(const AppearanceSettings(), Brightness.light),
      home: Scaffold(
        body: Padding(padding: const EdgeInsets.all(16), child: child),
      ),
    ),
  );
}

void main() {
  const options = [
    PickerOption(value: 'a', label: 'Alpha', icon: Icons.star),
    PickerOption(value: 'b', label: 'Beta', icon: Icons.flag),
  ];

  testWidgets('shows the chosen option and picks another from the sheet', (
    tester,
  ) async {
    String? value = 'a';
    await _pump(
      tester,
      StatefulBuilder(
        builder: (context, setState) => PickerField<String>(
          label: 'Letter',
          value: value,
          options: options,
          onChanged: (v) => setState(() => value = v),
        ),
      ),
    );
    expect(find.text('Alpha'), findsOneWidget);
    await tester.tap(find.byType(PickerField<String>));
    await tester.pumpAndSettle();
    expect(find.text('Beta'), findsOneWidget);
    expect(find.byIcon(Icons.check_circle), findsOneWidget);
    await tester.tap(find.text('Beta'));
    await tester.pumpAndSettle();
    expect(value, 'b');
    expect(find.text('Beta'), findsOneWidget);
  });

  testWidgets('the none entry clears the choice', (tester) async {
    String? value = 'a';
    await _pump(
      tester,
      StatefulBuilder(
        builder: (context, setState) => PickerField<String>(
          label: 'Letter',
          value: value,
          emptyLabel: 'Nothing',
          options: options,
          onChanged: (v) => setState(() => value = v),
        ),
      ),
    );
    await tester.tap(find.byType(PickerField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Nothing'));
    await tester.pumpAndSettle();
    expect(value, isNull);
    expect(find.text('Nothing'), findsOneWidget);
  });

  testWidgets('dismissing the sheet changes nothing', (tester) async {
    var calls = 0;
    await _pump(
      tester,
      PickerField<String>(
        label: 'Letter',
        value: 'a',
        options: options,
        onChanged: (_) => calls++,
      ),
    );
    await tester.tap(find.byType(PickerField<String>));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(calls, 0);
  });

  testWidgets('search narrows a long list', (tester) async {
    await _pump(
      tester,
      PickerField<String>(
        label: 'Letter',
        value: null,
        searchable: true,
        options: options,
        onChanged: (_) {},
      ),
    );
    await tester.tap(find.byType(PickerField<String>));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'bet');
    await tester.pumpAndSettle();
    expect(find.text('Beta'), findsOneWidget);
    expect(find.text('Alpha'), findsNothing);
  });

  testWidgets('payment methods are listed with Not set first', (tester) async {
    String? method;
    await _pump(
      tester,
      PaymentMethodField(value: method, onChanged: (v) => method = v),
    );
    expect(find.text('Not set'), findsOneWidget);
    await tester.tap(find.byType(PickerField<String>));
    await tester.pumpAndSettle();
    for (final name in paymentMethodIcons.keys) {
      expect(find.text(name), findsOneWidget);
    }
    await tester.tap(find.text('E-wallet'));
    await tester.pumpAndSettle();
    expect(method, 'E-wallet');
  });
}
