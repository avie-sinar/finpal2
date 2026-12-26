import 'package:finance_planner/core/theme/app_theme.dart';
import 'package:finance_planner/core/theme/appearance_settings.dart';
import 'package:finance_planner/features/foundation/data/profile_repository.dart';
import 'package:finance_planner/features/settings/presentation/settings_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('lists every settings page with a description', (tester) async {
    tester.view.physicalSize = const Size(800, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [defaultCurrencyProvider.overrideWith((ref) => 'MYR')],
        child: MaterialApp(
          theme: AppTheme.build(const AppearanceSettings(), Brightness.light),
          home: const SettingsScreen(),
        ),
      ),
    );
    for (final title in [
      'Appearance',
      'Default currency',
      'Reminders',
      'Backup & restore',
      'Check stored files',
    ]) {
      expect(find.text(title), findsOneWidget, reason: title);
    }
    expect(find.text('Theme, colours, density and text size'), findsOneWidget);
  });
}
