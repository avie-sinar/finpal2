import 'package:finance_planner/core/theme/app_style.dart';
import 'package:finance_planner/core/widgets/category_icons.dart';
import 'package:finance_planner/core/widgets/menu_group.dart';
import 'package:material_ui/material_ui.dart';

/// Small heading above a card on the main tabs, with an optional action.
class SectionHeader extends StatelessWidget {
  const SectionHeader({
    required this.title,
    this.actionLabel,
    this.onAction,
    this.padding = const EdgeInsets.fromLTRB(4, 20, 4, 8),
    super.key,
  });

  final String title;
  final String? actionLabel;
  final VoidCallback? onAction;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: padding,
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: textTheme.titleSmall?.copyWith(
                color: scheme.onSurfaceVariant,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.2,
              ),
            ),
          ),
          if (actionLabel != null)
            InkWell(
              onTap: onAction,
              borderRadius: BorderRadius.circular(8),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                child: Text(
                  actionLabel!,
                  style: textTheme.labelLarge?.copyWith(color: scheme.primary),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// One row inside a [MenuGroup]: a tile, a title with a line under it and
/// something on the right. The data counterpart of `MenuTile`.
class RowTile extends StatelessWidget {
  const RowTile({
    required this.leading,
    required this.title,
    this.subtitle,
    this.subtitleColor,
    this.trailing,
    this.onTap,
    this.leftPadding = 16,
    this.footer,
    super.key,
  });

  final Widget leading;
  final String title;
  final String? subtitle;

  /// Shown under the subtitle (small chips, say).
  final Widget? footer;
  final Color? subtitleColor;
  final Widget? trailing;
  final VoidCallback? onTap;

  /// Extra room on the left, for rows nested under another row.
  final double leftPadding;

  /// Where a [MenuGroup] divider should start for rows with a 40 px tile.
  static const double dividerIndent = 68;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: EdgeInsets.fromLTRB(leftPadding, 10, 16, 10),
        child: Row(
          children: [
            leading,
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.titleMedium,
                  ),
                  if (subtitle != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      subtitle!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.bodySmall?.copyWith(
                        color: subtitleColor ?? scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                  if (footer != null) ...[const SizedBox(height: 4), footer!],
                ],
              ),
            ),
            if (trailing != null) ...[const SizedBox(width: 12), trailing!],
          ],
        ),
      ),
    );
  }
}

/// A category shown as a rounded square, matching [IconTile].
class CategoryTile extends StatelessWidget {
  const CategoryTile({
    this.colorValue,
    this.iconKey,
    this.size = 40,
    super.key,
  });

  final int? colorValue;
  final String? iconKey;
  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = colorValue == null ? scheme.outline : Color(colorValue!);
    return IconTile(icon: iconForKey(iconKey), color: color, size: size);
  }
}

/// Friendly empty state used by the main tabs.
class EmptyState extends StatelessWidget {
  const EmptyState({
    required this.icon,
    required this.title,
    this.message,
    this.action,
    super.key,
  });

  final IconData icon;
  final String title;
  final String? message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconTile(icon: icon, color: scheme.primary, size: 72),
            const SizedBox(height: 20),
            Text(
              title,
              textAlign: TextAlign.center,
              style: textTheme.titleMedium,
            ),
            if (message != null) ...[
              const SizedBox(height: 8),
              Text(
                message!,
                textAlign: TextAlign.center,
                style: textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
            if (action != null) ...[const SizedBox(height: 20), action!],
          ],
        ),
      ),
    );
  }
}

/// The accent-coloured card at the top of a screen. Text on it should use
/// `colorScheme.onPrimary`.
class HeroSurface extends StatelessWidget {
  const HeroSurface({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(context.appStyle.radius),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            scheme.primary,
            Color.lerp(scheme.primary, Colors.black, 0.28)!,
          ],
        ),
      ),
      child: child,
    );
  }
}

/// A label on the left and a value on the right, for detail screens.
class InfoRow extends StatelessWidget {
  const InfoRow({required this.label, this.value, this.trailing, super.key});

  final String label;
  final String? value;

  /// Shown instead of [value] when given, such as an amount.
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Text(
              label,
              style: textTheme.bodyMedium?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
          const SizedBox(width: 16),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 220),
            child:
                trailing ??
                Text(
                  value ?? '-',
                  textAlign: TextAlign.end,
                  style: textTheme.bodyLarge,
                ),
          ),
        ],
      ),
    );
  }
}
