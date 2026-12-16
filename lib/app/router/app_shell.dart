import 'package:finance_planner/app/router/app_router.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// Index of the "More" tab, which does not show the quick-action button.
const int _moreTabIndex = 4;

class AppShell extends StatelessWidget {
  const AppShell({required this.shell, super.key});

  final StatefulNavigationShell shell;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: shell,
      floatingActionButton: shell.currentIndex == _moreTabIndex
          ? null
          : FloatingActionButton(
              tooltip: 'Quick actions',
              onPressed: () => _showQuickActions(context),
              child: const Icon(Icons.add),
            ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: shell.currentIndex,
        onDestinationSelected: (index) => shell.goBranch(
          index,
          initialLocation: index == shell.currentIndex,
        ),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.dashboard_outlined),
            selectedIcon: Icon(Icons.dashboard),
            label: 'Dashboard',
          ),
          NavigationDestination(
            icon: Icon(Icons.receipt_long_outlined),
            selectedIcon: Icon(Icons.receipt_long),
            label: 'Transactions',
          ),
          NavigationDestination(
            icon: Icon(Icons.description_outlined),
            selectedIcon: Icon(Icons.description),
            label: 'Documents',
          ),
          NavigationDestination(
            icon: Icon(Icons.event_repeat_outlined),
            selectedIcon: Icon(Icons.event_repeat),
            label: 'Commitments',
          ),
          NavigationDestination(
            icon: Icon(Icons.more_horiz),
            selectedIcon: Icon(Icons.more_horiz),
            label: 'More',
          ),
        ],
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
