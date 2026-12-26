import 'package:finance_planner/core/theme/appearance_settings.dart';
import 'package:finance_planner/core/theme/contrast.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('AppearanceSettings', () {
    test('defaults', () {
      const s = AppearanceSettings();
      expect(s.mode, ThemeModeSetting.system);
      expect(s.presetId, 'ocean');
      expect(s.customSeedValue, isNull);
      expect(s.textScale, 1.0);
    });

    test('JSON round trip keeps every field', () {
      const original = AppearanceSettings(
        mode: ThemeModeSetting.dark,
        presetId: 'forest',
        customSeedValue: 0xFF1B8A5A,
        darkPresetId: 'rose',
        customDarkSeedValue: 0xFF336699,
        incomeColorValue: 0xFF00AA00,
        surfaceStyle: SurfaceStyle.elevated,
        radius: RadiusScale.round,
        density: DensitySetting.compact,
        textScale: 1.15,
        navLabels: NavLabelStyle.selectedOnly,
      );
      final restored = AppearanceSettings.fromJson(original.toJson());
      expect(restored, original);
      expect(restored.hashCode, original.hashCode);
    });

    test('dark mode has no colour of its own by default', () {
      const s = AppearanceSettings();
      expect(s.hasDarkColour, isFalse);
      expect(s.darkPresetId, isNull);
      expect(s.customDarkSeedValue, isNull);
    });

    test('a dark colour can be set and cleared', () {
      final s = const AppearanceSettings().copyWith(
        darkPresetId: 'teal',
        customDarkSeedValue: 0xFF123456,
      );
      expect(s.hasDarkColour, isTrue);
      expect(s.copyWith(clearCustomDarkSeed: true).darkPresetId, 'teal');
      expect(s.copyWith(clearCustomDarkSeed: true).customDarkSeedValue, isNull);
      final cleared = s.copyWith(clearDarkColour: true);
      expect(cleared.hasDarkColour, isFalse);
      expect(cleared.customDarkSeedValue, isNull);
    });

    test('unknown or wrong-typed values fall back to defaults', () {
      final s = AppearanceSettings.fromJson({
        'mode': 'sepia',
        'presetId': 42,
        'customSeedValue': 'red',
        'surfaceStyle': null,
        'radius': 'huge',
        'textScale': 'big',
      });
      expect(s, const AppearanceSettings());
    });

    test('text scale is clamped', () {
      expect(
        AppearanceSettings.fromJson({'textScale': 5.0}).textScale,
        AppearanceSettings.maxTextScale,
      );
      expect(
        AppearanceSettings.fromJson({'textScale': 0.1}).textScale,
        AppearanceSettings.minTextScale,
      );
      expect(
        const AppearanceSettings().copyWith(textScale: 9).textScale,
        AppearanceSettings.maxTextScale,
      );
    });

    test('copyWith can clear the custom colour', () {
      const withSeed = AppearanceSettings(customSeedValue: 0xFF123456);
      expect(withSeed.copyWith(clearCustomSeed: true).customSeedValue, isNull);
      expect(
        withSeed.copyWith(mode: ThemeModeSetting.dark).customSeedValue,
        0xFF123456,
      );
    });
  });

  test('the message position is saved, restored and defaults to bottom', () {
    expect(const AppearanceSettings().messagePosition, MessagePosition.bottom);
    final top = const AppearanceSettings().copyWith(
      messagePosition: MessagePosition.top,
    );
    expect(
      AppearanceSettings.fromJson(top.toJson()).messagePosition,
      MessagePosition.top,
    );
    expect(
      AppearanceSettings.fromJson({
        'messagePosition': 'sideways',
      }).messagePosition,
      MessagePosition.bottom,
    );
  });

  group('hex colours', () {
    test('parse', () {
      expect(parseHexColor('#1B8A5A'), 0xFF1B8A5A);
      expect(parseHexColor('1b8a5a'), 0xFF1B8A5A);
      expect(parseHexColor('#801B8A5A'), 0x801B8A5A);
      expect(parseHexColor('#12345'), isNull);
      expect(parseHexColor('zzzzzz'), isNull);
      expect(parseHexColor(''), isNull);
    });

    test('format', () {
      expect(toHexColor(0xFF1B8A5A), '#1B8A5A');
      expect(toHexColor(0xFF000000), '#000000');
    });
  });
}
