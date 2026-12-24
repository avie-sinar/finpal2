import 'package:finance_planner/core/theme/app_theme.dart';
import 'package:finance_planner/core/theme/appearance_settings.dart';
import 'package:finance_planner/core/widgets/feedback.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Future<void> open(WidgetTester tester, MessageKind kind) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.build(const AppearanceSettings(), Brightness.light),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showMessage(context, 'Saved.', kind: kind),
              child: const Text('go'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('go'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  testWidgets('a message floats and shows its text and icon', (tester) async {
    await open(tester, MessageKind.success);
    expect(find.text('Saved.'), findsOneWidget);
    expect(find.byIcon(Icons.check_circle_outline), findsOneWidget);
    final bar = tester.widget<SnackBar>(find.byType(SnackBar));
    expect(
      bar.behavior ?? SnackBarBehavior.floating,
      SnackBarBehavior.floating,
    );
  });

  testWidgets('an error message has its own icon', (tester) async {
    await open(tester, MessageKind.error);
    expect(find.byIcon(Icons.error_outline), findsOneWidget);
  });
}
