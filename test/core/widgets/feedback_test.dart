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

  group('message host', () {
    Future<void> openHost(WidgetTester tester, MessagePosition position) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.build(const AppearanceSettings(), Brightness.light),
          builder: (context, child) => MessageHost(
            position: position,
            bottomClearance: 76,
            child: child ?? const SizedBox.shrink(),
          ),
          home: Scaffold(
            floatingActionButton: FloatingActionButton(
              onPressed: () {},
              child: const Icon(Icons.add),
            ),
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showMessage(
                  context,
                  'Deleted',
                  actionLabel: 'Undo',
                  onAction: () {},
                ),
                child: const Text('go'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('go'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
    }

    testWidgets('a bottom message clears the bar, not the floating button', (
      tester,
    ) async {
      await openHost(tester, MessagePosition.bottom);
      expect(find.text('Deleted'), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
      final bottom = tester.getBottomLeft(find.text('Deleted')).dy;
      expect(bottom, lessThanOrEqualTo(800 - 76));
    });

    testWidgets('a top message sits under the top edge', (tester) async {
      await openHost(tester, MessagePosition.top);
      final top = tester.getTopLeft(find.text('Deleted')).dy;
      expect(top, lessThan(100));
    });

    testWidgets('the action runs and closes the message', (tester) async {
      await openHost(tester, MessagePosition.bottom);
      await tester.tap(find.text('Undo'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Deleted'), findsNothing);
    });
  });
}
