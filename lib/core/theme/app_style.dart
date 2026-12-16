import 'package:finance_planner/core/theme/appearance_settings.dart';
import 'package:material_ui/material_ui.dart';

/// Colours with a financial meaning. Widgets read these instead of hard-coding
/// green and red, so users can recolour them and dark mode stays legible.
@immutable
class FinanceColors extends ThemeExtension<FinanceColors> {
  const FinanceColors({
    required this.income,
    required this.expense,
    required this.transfer,
    required this.warning,
  });

  factory FinanceColors.defaults(Brightness brightness) {
    final dark = brightness == Brightness.dark;
    return FinanceColors(
      income: dark ? const Color(0xFF66BB6A) : const Color(0xFF2E7D32),
      expense: dark ? const Color(0xFFEF9A9A) : const Color(0xFFC62828),
      transfer: dark ? const Color(0xFF90CAF9) : const Color(0xFF1565C0),
      warning: dark ? const Color(0xFFFFCC80) : const Color(0xFFE65100),
    );
  }

  final Color income;
  final Color expense;
  final Color transfer;
  final Color warning;

  @override
  FinanceColors copyWith({
    Color? income,
    Color? expense,
    Color? transfer,
    Color? warning,
  }) {
    return FinanceColors(
      income: income ?? this.income,
      expense: expense ?? this.expense,
      transfer: transfer ?? this.transfer,
      warning: warning ?? this.warning,
    );
  }

  @override
  FinanceColors lerp(ThemeExtension<FinanceColors>? other, double t) {
    if (other is! FinanceColors) return this;
    return FinanceColors(
      income: Color.lerp(income, other.income, t)!,
      expense: Color.lerp(expense, other.expense, t)!,
      transfer: Color.lerp(transfer, other.transfer, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
    );
  }
}

/// Shape, surface and spacing tokens chosen in appearance settings.
@immutable
class AppStyle extends ThemeExtension<AppStyle> {
  const AppStyle({
    required this.radius,
    required this.surfaceStyle,
    required this.spacingScale,
  });

  final double radius;
  final SurfaceStyle surfaceStyle;

  /// 1.0 for comfortable, smaller for compact.
  final double spacingScale;

  double space(double base) => base * spacingScale;

  @override
  AppStyle copyWith({
    double? radius,
    SurfaceStyle? surfaceStyle,
    double? spacingScale,
  }) {
    return AppStyle(
      radius: radius ?? this.radius,
      surfaceStyle: surfaceStyle ?? this.surfaceStyle,
      spacingScale: spacingScale ?? this.spacingScale,
    );
  }

  @override
  AppStyle lerp(ThemeExtension<AppStyle>? other, double t) {
    if (other is! AppStyle) return this;
    return AppStyle(
      radius: radius + (other.radius - radius) * t,
      surfaceStyle: t < 0.5 ? surfaceStyle : other.surfaceStyle,
      spacingScale: spacingScale + (other.spacingScale - spacingScale) * t,
    );
  }
}

extension AppThemeContext on BuildContext {
  FinanceColors get financeColors => Theme.of(this).extension<FinanceColors>()!;
  AppStyle get appStyle => Theme.of(this).extension<AppStyle>()!;
}
