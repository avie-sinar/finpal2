import 'package:finance_planner/core/theme/app_theme.dart';
import 'package:finance_planner/core/theme/appearance_settings.dart';
import 'package:finance_planner/features/backup/data/backup_providers.dart';
import 'package:finance_planner/features/settings/presentation/about_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('shows the version and what is stored and shared', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appVersionProvider.overrideWithValue(() async => '1.2.3')],
        child: MaterialApp(
          theme: AppTheme.build(const AppearanceSettings(), Brightness.light),
          home: const AboutScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Version 1.2.3'), findsOneWidget);
    for (final point in privacyPoints) {
      expect(find.text(point.title), findsOneWidget, reason: point.title);
    }
    expect(find.text('Open-source licences'), findsOneWidget);
  });

  test('the privacy text says Drive backups are not password-locked', () {
    final drive = privacyPoints.firstWhere((p) => p.title.contains('Drive'));
    expect(drive.text, contains('not password-protected'));
    expect(drive.text, contains('only when you choose'));
  });
}
