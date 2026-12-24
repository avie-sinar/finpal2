import 'package:finance_planner/core/theme/app_theme.dart';
import 'package:finance_planner/core/theme/appearance_settings.dart';
import 'package:finance_planner/core/widgets/list_widgets.dart';
import 'package:finance_planner/core/widgets/menu_group.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Widget _host(Widget child) => MaterialApp(
  theme: AppTheme.build(const AppearanceSettings(), Brightness.light),
  home: Scaffold(body: SingleChildScrollView(child: child)),
);

void main() {
  testWidgets('a section header shows its action and calls it', (tester) async {
    var taps = 0;
    await tester.pumpWidget(
      _host(
        SectionHeader(
          title: 'Due soon',
          actionLabel: 'See all',
          onAction: () => taps++,
        ),
      ),
    );
    expect(find.text('Due soon'), findsOneWidget);
    await tester.tap(find.text('See all'));
    expect(taps, 1);
  });

  testWidgets('a row tile shows title, subtitle and trailing and taps', (
    tester,
  ) async {
    var taps = 0;
    await tester.pumpWidget(
      _host(
        MenuGroup(
          dividerIndent: RowTile.dividerIndent,
          children: [
            RowTile(
              leading: const IconTile(icon: Icons.home, color: Colors.teal),
              title: 'Rent',
              subtitle: 'Monthly',
              trailing: const Text('RM 1,000.00'),
              onTap: () => taps++,
            ),
            const RowTile(
              leading: IconTile(icon: Icons.work, color: Colors.blue),
              title: 'Salary',
            ),
          ],
        ),
      ),
    );
    expect(find.text('Rent'), findsOneWidget);
    expect(find.text('Monthly'), findsOneWidget);
    expect(find.text('RM 1,000.00'), findsOneWidget);
    expect(find.text('Salary'), findsOneWidget);
    await tester.tap(find.text('Rent'));
    expect(taps, 1);
  });

  testWidgets('an empty state shows its title, message and action', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        const SizedBox(
          height: 500,
          child: EmptyState(
            icon: Icons.inbox,
            title: 'Nothing here',
            message: 'Add something.',
            action: Text('Add'),
          ),
        ),
      ),
    );
    expect(find.text('Nothing here'), findsOneWidget);
    expect(find.text('Add something.'), findsOneWidget);
    expect(find.text('Add'), findsOneWidget);
  });
}
