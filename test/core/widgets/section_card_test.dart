import 'package:finance_planner/core/theme/app_theme.dart';
import 'package:finance_planner/core/theme/appearance_settings.dart';
import 'package:finance_planner/core/widgets/menu_group.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('a section card shows icon, title, line, trailing and content', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.build(const AppearanceSettings(), Brightness.light),
        home: const Scaffold(
          body: SectionCard(
            icon: Icons.palette_outlined,
            color: Color(0xFFEC4899),
            title: 'Colour theme',
            subtitle: 'Pick one',
            trailing: Text('end'),
            child: Text('content'),
          ),
        ),
      ),
    );
    expect(find.byIcon(Icons.palette_outlined), findsOneWidget);
    for (final text in ['Colour theme', 'Pick one', 'end', 'content']) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
  });

  testWidgets('without content it is just the header', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.build(const AppearanceSettings(), Brightness.light),
        home: const Scaffold(
          body: SectionCard(
            icon: Icons.info_outline,
            color: Color(0xFF64748B),
            title: 'Only a title',
          ),
        ),
      ),
    );
    expect(find.text('Only a title'), findsOneWidget);
  });
}
