import 'package:finance_planner/app/app.dart';
import 'package:finance_planner/core/theme/appearance_controller.dart';
import 'package:finance_planner/features/backup/data/backup_startup.dart';
import 'package:finance_planner/features/reports/data/pdf_fonts.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  registerBundledFontLicense();
  // Before anything opens the database: finishes a restore that was asked for.
  await applyPendingRestoreOnStart();
  // Loaded before the first frame so the saved theme is applied immediately.
  final preferences = await SharedPreferences.getInstance();
  runApp(
    ProviderScope(
      overrides: [sharedPreferencesProvider.overrideWithValue(preferences)],
      child: const FinancePlannerApp(),
    ),
  );
}
