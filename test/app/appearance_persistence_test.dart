import 'package:finance_planner/core/theme/appearance_controller.dart';
import 'package:finance_planner/core/theme/appearance_settings.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

ProviderContainer _container(SharedPreferences prefs) {
  final container = ProviderContainer(
    overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
  );
  addTearDown(container.dispose);
  return container;
}

void main() {
  test('a saved theme is restored by a fresh provider container', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();

    final first = _container(prefs);
    await first
        .read(appearanceProvider.notifier)
        .apply(
          const AppearanceSettings(
            mode: ThemeModeSetting.dark,
            presetId: 'forest',
            radius: RadiusScale.round,
            textScale: 1.2,
          ),
        );

    // A new container stands in for an app restart: nothing is shared with
    // the first one except what was written to SharedPreferences.
    final second = _container(prefs);
    final restored = second.read(appearanceProvider);
    expect(restored.mode, ThemeModeSetting.dark);
    expect(restored.presetId, 'forest');
    expect(restored.radius, RadiusScale.round);
    expect(restored.textScale, 1.2);
  });

  test('defaults are used when nothing is saved', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    expect(
      _container(prefs).read(appearanceProvider),
      const AppearanceSettings(),
    );
  });

  test('a corrupt saved value falls back to defaults', () async {
    SharedPreferences.setMockInitialValues({appearancePrefsKey: '{not json'});
    final prefs = await SharedPreferences.getInstance();
    expect(
      _container(prefs).read(appearanceProvider),
      const AppearanceSettings(),
    );
  });

  test('reset restores and saves the defaults', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final container = _container(prefs);
    final controller = container.read(appearanceProvider.notifier);
    await controller.apply(
      const AppearanceSettings(mode: ThemeModeSetting.dark),
    );
    await controller.reset();
    expect(container.read(appearanceProvider), const AppearanceSettings());
    expect(
      _container(prefs).read(appearanceProvider),
      const AppearanceSettings(),
    );
  });
}
