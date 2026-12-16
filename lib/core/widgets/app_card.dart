import 'package:finance_planner/core/theme/app_style.dart';
import 'package:finance_planner/core/theme/appearance_settings.dart';
import 'package:material_ui/material_ui.dart';

/// Card surface that follows the user's corner radius and surface style.
class AppCard extends StatelessWidget {
  const AppCard({
    required this.child,
    this.padding,
    this.onTap,
    super.key,
  });

  final Widget child;
  final EdgeInsetsGeometry? padding;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final style = context.appStyle;
    final scheme = Theme.of(context).colorScheme;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(style.radius),
      side: style.surfaceStyle == SurfaceStyle.flat
          ? BorderSide(color: scheme.outlineVariant)
          : BorderSide.none,
    );
    final (color, elevation) = switch (style.surfaceStyle) {
      SurfaceStyle.flat => (scheme.surface, 0.0),
      SurfaceStyle.tinted => (scheme.surfaceContainerLow, 0.0),
      SurfaceStyle.elevated => (scheme.surfaceContainerLowest, 2.0),
    };
    return Material(
      color: color,
      elevation: elevation,
      shape: shape,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: padding ?? EdgeInsets.all(style.space(16)),
          child: child,
        ),
      ),
    );
  }
}
