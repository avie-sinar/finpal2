import 'package:finance_planner/app/router/app_router.dart';
import 'package:finance_planner/app/startup_gate.dart';
import 'package:finance_planner/core/theme/app_theme.dart';
import 'package:finance_planner/core/theme/appearance_controller.dart';
import 'package:finance_planner/core/theme/appearance_settings.dart';
import 'package:finance_planner/core/widgets/feedback.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

class FinancePlannerApp extends ConsumerWidget {
  const FinancePlannerApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(appearanceProvider);
    final router = ref.watch(appRouterProvider);
    return MaterialApp.router(
      title: 'Finance Planner',
      debugShowCheckedModeBanner: false,
      routerConfig: router,
      theme: AppTheme.build(settings, Brightness.light),
      darkTheme: AppTheme.build(settings, Brightness.dark),
      themeMode: AppTheme.themeMode(settings),
      builder: (context, child) {
        // Layer the user's text size on top of the system text size.
        final media = MediaQuery.of(context);
        final systemFactor = media.textScaler.scale(1);
        final combined = (systemFactor * settings.textScale)
            .clamp(0.8, 2.0)
            .toDouble();
        return MediaQuery(
          data: media.copyWith(textScaler: TextScaler.linear(combined)),
          child: MessageHost(
            position: settings.messagePosition,
            // Keep messages clear of the floating navigation bar (its height
            // plus the gap under it) so they sit in one place everywhere.
            bottomClearance:
                (settings.navLabels == NavLabelStyle.hidden ? 56 : 68) + 8,
            child: StartupGate(child: child ?? const SizedBox.shrink()),
          ),
        );
      },
    );
  }
}
