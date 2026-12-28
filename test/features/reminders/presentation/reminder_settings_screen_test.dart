import 'package:finance_planner/core/theme/app_theme.dart';
import 'package:finance_planner/core/theme/appearance_settings.dart';
import 'package:finance_planner/features/reminders/data/notification_settings_repository.dart';
import 'package:finance_planner/features/reminders/domain/reminder_models.dart';
import 'package:finance_planner/features/reminders/presentation/reminder_settings_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

final ThemeData _theme = AppTheme.build(
  const AppearanceSettings(),
  Brightness.light,
);

Future<void> _pump(
  WidgetTester tester, {
  required bool allowed,
  ReminderSettings? settings,
}) async {
  tester.view.physicalSize = const Size(800, 2000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        reminderSettingsProvider.overrideWith(
          (ref) => Stream.value(settings ?? ReminderSettings.defaults()),
        ),
        notificationsAllowedProvider.overrideWith((ref) async => allowed),
      ],
      child: MaterialApp(theme: _theme, home: const ReminderSettingsScreen()),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('offers to allow notifications when they are off', (
    tester,
  ) async {
    await _pump(tester, allowed: false);
    expect(find.text('Notifications are off for this app'), findsOneWidget);
    expect(find.text('Allow'), findsOneWidget);
  });

  testWidgets('says so when notifications are allowed', (tester) async {
    await _pump(tester, allowed: true);
    expect(find.text('Notifications are allowed'), findsOneWidget);
    expect(find.text('Allow'), findsNothing);
  });

  testWidgets('shows each kind with its default timing', (tester) async {
    await _pump(tester, allowed: true);
    for (final kind in NotificationKind.values) {
      expect(find.text(kind.label), findsOneWidget);
    }
    expect(find.text('3 days before, at 09:00'), findsOneWidget);
    expect(find.text('7 days before, at 09:00'), findsOneWidget);
    expect(find.text('Days before'), findsNWidgets(2));
    expect(find.text('Day of the month'), findsOneWidget);
    expect(find.text('On day 1 of each month, at 09:00'), findsOneWidget);
    expect(find.text('Time'), findsNWidgets(5));
  });

  testWidgets('a disabled kind hides its time controls', (tester) async {
    final defaults = ReminderSettings.defaults();
    await _pump(
      tester,
      allowed: true,
      settings: defaults.overriddenBy([
        defaults
            .of(NotificationKind.commitmentOverdue)
            .copyWith(enabled: false),
        defaults.of(NotificationKind.commitmentDue).copyWith(enabled: false),
      ]),
    );
    // The early reminder, the deadlines and the savings top-up.
    expect(find.text('Time'), findsNWidgets(3));
  });

  testWidgets('mentions that amounts are never shown', (tester) async {
    await _pump(tester, allowed: true);
    expect(find.textContaining('never amounts'), findsOneWidget);
  });

  testWidgets('has budget alert switches without time controls', (
    tester,
  ) async {
    await _pump(tester, allowed: true);
    expect(find.text('Budget alerts'), findsOneWidget);
    expect(find.text('At 80% of the limit'), findsOneWidget);
    expect(find.text('When spending passes the limit'), findsOneWidget);
    // Only the commitment and deadline kinds have a time.
    expect(find.text('Time'), findsNWidgets(5));
  });
}
