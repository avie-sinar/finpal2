import 'package:finance_planner/core/theme/app_style.dart';
import 'package:finance_planner/core/theme/app_theme.dart';
import 'package:finance_planner/core/theme/appearance_settings.dart';
import 'package:finance_planner/core/theme/contrast.dart';
import 'package:finance_planner/core/theme/theme_presets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  final settingsToCheck = <String, AppearanceSettings>{
    for (final preset in themePresets)
      preset.id: AppearanceSettings(presetId: preset.id),
    'custom yellow': const AppearanceSettings(customSeedValue: 0xFFFFEB3B),
    'custom black': const AppearanceSettings(customSeedValue: 0xFF000000),
    'custom white': const AppearanceSettings(customSeedValue: 0xFFFFFFFF),
  };

  for (final entry in settingsToCheck.entries) {
    for (final brightness in Brightness.values) {
      test('${entry.key} ${brightness.name}: text colours meet WCAG AA', () {
        final scheme = AppTheme.colorScheme(entry.value, brightness);
        expect(
          contrastRatio(scheme.primary, scheme.onPrimary),
          greaterThanOrEqualTo(wcagAaNormalText),
        );
        expect(
          contrastRatio(scheme.secondaryContainer, scheme.onSecondaryContainer),
          greaterThanOrEqualTo(wcagAaNormalText),
        );
        expect(
          contrastRatio(scheme.surface, scheme.onSurface),
          greaterThanOrEqualTo(wcagAaNormalText),
        );
        expect(
          contrastRatio(scheme.error, scheme.onError),
          greaterThanOrEqualTo(wcagAaNormalText),
        );
      });

      test(
        '${entry.key} ${brightness.name}: income and expense are legible',
        () {
          final scheme = AppTheme.colorScheme(entry.value, brightness);
          final colors = AppTheme.financeColors(entry.value, brightness);
          for (final color in [
            colors.income,
            colors.expense,
            colors.transfer,
            colors.warning,
          ]) {
            expect(
              contrastRatio(color, scheme.surface),
              greaterThanOrEqualTo(3),
            );
          }
        },
      );
    }
  }

  test('semantic colour overrides are applied', () {
    const settings = AppearanceSettings(incomeColorValue: 0xFF00FF00);
    final colors = AppTheme.financeColors(settings, Brightness.light);
    expect(colors.income, const Color(0xFF00FF00));
    expect(colors.expense, FinanceColors.defaults(Brightness.light).expense);
  });

  test('theme carries radius, density and surface style', () {
    const settings = AppearanceSettings(
      radius: RadiusScale.round,
      density: DensitySetting.compact,
      surfaceStyle: SurfaceStyle.flat,
    );
    final theme = AppTheme.build(settings, Brightness.light);
    final style = theme.extension<AppStyle>()!;
    expect(style.radius, 20);
    expect(style.surfaceStyle, SurfaceStyle.flat);
    expect(style.spacingScale, lessThan(1));
    expect(theme.visualDensity, VisualDensity.compact);
  });

  test('same settings build the same colour scheme', () {
    const settings = AppearanceSettings(presetId: 'rose');
    expect(
      AppTheme.colorScheme(settings, Brightness.dark),
      AppTheme.colorScheme(settings, Brightness.dark),
    );
  });
}
