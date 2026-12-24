import 'dart:convert';

import 'package:finance_planner/core/theme/appearance_settings.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

const String appearancePrefsKey = 'appearance.v1';

/// Must be overridden in `ProviderScope` with the loaded instance, so the
/// saved theme is available synchronously on the first frame.
final sharedPreferencesProvider = Provider<SharedPreferences>(
  (ref) => throw UnimplementedError(
    'sharedPreferencesProvider must be overridden at startup',
  ),
);

class AppearanceController extends Notifier<AppearanceSettings> {
  @override
  AppearanceSettings build() {
    final raw = ref
        .watch(sharedPreferencesProvider)
        .getString(appearancePrefsKey);
    if (raw == null) return const AppearanceSettings();
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, Object?>) {
        return AppearanceSettings.fromJson(decoded);
      }
    } on FormatException {
      // Corrupt value: fall through to defaults rather than failing startup.
    }
    return const AppearanceSettings();
  }

  /// Applies [next] immediately and persists it.
  Future<void> apply(AppearanceSettings next) async {
    state = next;
    await ref
        .read(sharedPreferencesProvider)
        .setString(appearancePrefsKey, jsonEncode(next.toJson()));
  }

  Future<void> reset() => apply(const AppearanceSettings());
}

final appearanceProvider =
    NotifierProvider<AppearanceController, AppearanceSettings>(
      AppearanceController.new,
    );
