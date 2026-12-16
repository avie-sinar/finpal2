import 'package:finance_planner/core/theme/app_style.dart';
import 'package:finance_planner/core/theme/appearance_settings.dart';
import 'package:finance_planner/core/theme/theme_presets.dart';
import 'package:material_ui/material_ui.dart';

/// Builds [ThemeData] from [AppearanceSettings]. Pure function: the same
/// settings always give the same theme.
class AppTheme {
  const AppTheme._();

  static Color seedFor(AppearanceSettings settings) {
    final custom = settings.customSeedValue;
    return custom != null ? Color(custom) : presetById(settings.presetId).seed;
  }

  static ThemeMode themeMode(AppearanceSettings settings) {
    return switch (settings.mode) {
      ThemeModeSetting.light => ThemeMode.light,
      ThemeModeSetting.dark => ThemeMode.dark,
      ThemeModeSetting.system => ThemeMode.system,
    };
  }

  static ColorScheme colorScheme(
    AppearanceSettings settings,
    Brightness brightness,
  ) {
    return ColorScheme.fromSeed(
      seedColor: seedFor(settings),
      brightness: brightness,
    );
  }

  static FinanceColors financeColors(
    AppearanceSettings settings,
    Brightness brightness,
  ) {
    final base = FinanceColors.defaults(brightness);
    Color pick(int? override, Color fallback) =>
        override != null ? Color(override) : fallback;
    return FinanceColors(
      income: pick(settings.incomeColorValue, base.income),
      expense: pick(settings.expenseColorValue, base.expense),
      transfer: pick(settings.transferColorValue, base.transfer),
      warning: pick(settings.warningColorValue, base.warning),
    );
  }

  static ThemeData build(AppearanceSettings settings, Brightness brightness) {
    final scheme = colorScheme(settings, brightness);
    final radius = settings.radius.px;
    final compact = settings.density == DensitySetting.compact;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(radius),
    );
    final inputBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(radius),
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: scheme.surface,
      visualDensity: compact ? VisualDensity.compact : VisualDensity.standard,
      appBarTheme: AppBarTheme(
        backgroundColor: scheme.surface,
        foregroundColor: scheme.onSurface,
        elevation: 0,
        scrolledUnderElevation: 1,
        centerTitle: false,
      ),
      inputDecorationTheme: InputDecorationTheme(
        border: inputBorder,
        enabledBorder: inputBorder,
        focusedBorder: inputBorder.copyWith(
          borderSide: BorderSide(color: scheme.primary, width: 2),
        ),
        isDense: compact,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(shape: shape),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(shape: shape),
      ),
      chipTheme: ChipThemeData(shape: shape),
      floatingActionButtonTheme: FloatingActionButtonThemeData(shape: shape),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: scheme.surfaceContainer,
        indicatorColor: scheme.secondaryContainer,
        height: compact ? 64 : 76,
        labelBehavior: switch (settings.navLabels) {
          NavLabelStyle.always => NavigationDestinationLabelBehavior.alwaysShow,
          NavLabelStyle.selectedOnly =>
            NavigationDestinationLabelBehavior.onlyShowSelected,
          NavLabelStyle.hidden => NavigationDestinationLabelBehavior.alwaysHide,
        },
      ),
      extensions: <ThemeExtension<dynamic>>[
        financeColors(settings, brightness),
        AppStyle(
          radius: radius,
          surfaceStyle: settings.surfaceStyle,
          spacingScale: compact ? 0.75 : 1.0,
        ),
      ],
    );
  }
}
