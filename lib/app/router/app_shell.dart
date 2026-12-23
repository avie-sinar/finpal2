import 'package:finance_planner/app/router/app_nav_bar.dart';
import 'package:finance_planner/app/router/app_router.dart';
import 'package:finance_planner/core/theme/app_style.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// Tabs that show no quick-action button: Documents has its own "Add receipt"
/// button (two buttons would overlap) and More has nothing to add.
const Set<int> _tabsWithoutQuickAction = {2, 4};

class AppShell extends StatelessWidget {
  const AppShell({required this.shell, super.key});

  final StatefulNavigationShell shell;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: shell,
      floatingActionButton: _tabsWithoutQuickAction.contains(shell.currentIndex)
          ? null
          : FloatingActionButton(
              tooltip: 'Quick actions',
              onPressed: () => _showQuickActions(context),
              child: const Icon(Icons.add),
            ),
      bottomNavigationBar: _FloatingBar(
        child: AppNavBar(
          selectedIndex: shell.currentIndex,
          onSelected: (index) => shell.goBranch(
            index,
            initialLocation: index == shell.currentIndex,
          ),
          items: const [
            NavItemData(
              icon: Icons.dashboard_outlined,
              selectedIcon: Icons.dashboard,
              label: 'Dashboard',
            ),
            NavItemData(
              icon: Icons.receipt_long_outlined,
              selectedIcon: Icons.receipt_long,
              label: 'Transactions',
            ),
            NavItemData(
              icon: Icons.description_outlined,
              selectedIcon: Icons.description,
              label: 'Documents',
            ),
            NavItemData(
              icon: Icons.event_repeat_outlined,
              selectedIcon: Icons.event_repeat,
              label: 'Commitments',
            ),
            NavItemData(
              icon: Icons.more_horiz,
              selectedIcon: Icons.more_horiz,
              label: 'More',
            ),
          ],
        ),
      ),
    );
  }

  void _showQuickActions(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _QuickAction(
              icon: Icons.add_card_outlined,
              label: 'Add transaction',
              route: AppRoutes.addTransaction,
              sheetContext: sheetContext,
            ),
            _QuickAction(
              icon: Icons.document_scanner_outlined,
              label: 'Scan receipt',
              route: AppRoutes.scanReceipt,
              sheetContext: sheetContext,
            ),
            _QuickAction(
              icon: Icons.event_available_outlined,
              label: 'Add commitment',
              route: AppRoutes.addCommitment,
              sheetContext: sheetContext,
            ),
          ],
        ),
      ),
    );
  }
}

/// The navigation bar as a rounded panel floating above the bottom edge.
class _FloatingBar extends StatelessWidget {
  const _FloatingBar({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final radius = context.appStyle.radius + 12;
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
        child: Material(
          color: scheme.surfaceContainer,
          elevation: 3,
          shadowColor: scheme.shadow,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radius),
            side: BorderSide(
              color: scheme.outlineVariant.withValues(alpha: 0.5),
            ),
          ),
          clipBehavior: Clip.antiAlias,
          // The panel already sits above the system bar.
          child: MediaQuery.removePadding(
            context: context,
            removeBottom: true,
            child: child,
          ),
        ),
      ),
    );
  }
}

class _QuickAction extends StatelessWidget {
  const _QuickAction({
    required this.icon,
    required this.label,
    required this.route,
    required this.sheetContext,
  });

  final IconData icon;
  final String label;
  final String route;
  final BuildContext sheetContext;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: Icon(icon),
      title: Text(label),
      onTap: () {
        // Grab the router before the sheet closes; this context is
        // deactivated once the sheet is popped.
        final router = GoRouter.of(context);
        Navigator.of(sheetContext).pop();
        router.push(route);
      },
    );
  }
}
