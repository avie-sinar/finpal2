import 'package:finance_planner/core/theme/app_style.dart';
import 'package:finance_planner/core/theme/appearance_settings.dart';
import 'package:finance_planner/core/theme/theme_presets.dart';
import 'package:material_ui/material_ui.dart';

/// Builds [ThemeData] from [AppearanceSettings]. Pure function: the same
/// settings always give the same theme.
class AppTheme {
  const AppTheme._();

  /// The seed colour for [brightness]: dark mode uses its own colour when one
  /// is set, otherwise the same colour as light mode.
  static Color seedFor(
    AppearanceSettings settings, [
    Brightness brightness = Brightness.light,
  ]) {
    if (brightness == Brightness.dark && settings.hasDarkColour) {
      final custom = settings.customDarkSeedValue;
      return custom != null
          ? Color(custom)
          : presetById(settings.darkPresetId!).seed;
    }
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
      seedColor: seedFor(settings, brightness),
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
    // Fields are filled, rounded and have no outline until focused.
    final inputBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(radius),
      borderSide: BorderSide.none,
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
        filled: true,
        fillColor: scheme.surfaceContainerHigh,
        border: inputBorder,
        enabledBorder: inputBorder,
        focusedBorder: inputBorder.copyWith(
          borderSide: BorderSide(color: scheme.primary, width: 2),
        ),
        errorBorder: inputBorder.copyWith(
          borderSide: BorderSide(color: scheme.error),
        ),
        focusedErrorBorder: inputBorder.copyWith(
          borderSide: BorderSide(color: scheme.error, width: 2),
        ),
        isDense: compact,
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: scheme.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(radius + 8)),
        ),
      ),
      dialogTheme: DialogThemeData(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radius + 8),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(shape: shape),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(shape: shape),
      ),
      chipTheme: ChipThemeData(shape: shape),
      floatingActionButtonTheme: FloatingActionButtonThemeData(shape: shape),
      // The bar is drawn by a floating rounded panel in the app shell, so the
      // bar itself is transparent.
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        indicatorColor: scheme.primaryContainer,
        indicatorShape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radius + 4),
        ),
        height: compact ? 60 : 68,
        iconTheme: WidgetStateProperty.resolveWith(
          (states) => IconThemeData(
            color: states.contains(WidgetState.selected)
                ? scheme.onPrimaryContainer
                : scheme.onSurfaceVariant,
          ),
        ),
        labelBehavior: switch (settings.navLabels) {
          NavLabelStyle.always => NavigationDestinationLabelBehavior.alwaysShow,
          NavLabelStyle.selectedOnly =>
            NavigationDestinationLabelBehavior.onlyShowSelected,
          NavLabelStyle.hidden => NavigationDestinationLabelBehavior.alwaysHide,
        },
      ),
      // Messages float above the navigation bar as rounded cards.
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: scheme.inverseSurface,
        contentTextStyle: TextStyle(color: scheme.onInverseSurface),
        actionTextColor: scheme.inversePrimary,
        elevation: 4,
        insetPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radius + 4),
        ),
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
