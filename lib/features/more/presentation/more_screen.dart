import 'package:finance_planner/app/router/app_router.dart';
import 'package:finance_planner/features/account/presentation/account_header.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

class MoreScreen extends StatelessWidget {
  const MoreScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('More')),
      body: ListView(
        children: [
          const AccountHeader(),
          ListTile(
            leading: const Icon(Icons.cloud_outlined),
            title: const Text('Google Drive Sync'),
            subtitle: const Text(
              'Back up and restore your financial data using Google Drive.',
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.push(AppRoutes.driveSync),
          ),
          _tile(
            context,
            Icons.account_balance_wallet_outlined,
            'Planner',
            AppRoutes.planner,
          ),
          _tile(context, Icons.pie_chart_outline, 'Budgets', AppRoutes.budgets),
          _tile(
            context,
            Icons.bar_chart_outlined,
            'Reports',
            AppRoutes.reports,
          ),
          _tile(
            context,
            Icons.account_balance_outlined,
            'Accounts',
            AppRoutes.accounts,
          ),
          _tile(
            context,
            Icons.category_outlined,
            'Categories',
            AppRoutes.categories,
          ),
          _tile(
            context,
            Icons.settings_outlined,
            'Settings',
            AppRoutes.settings,
          ),
        ],
      ),
    );
  }

  Widget _tile(
    BuildContext context,
    IconData icon,
    String title,
    String route,
  ) {
    return ListTile(
      leading: Icon(icon),
      title: Text(title),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => context.push(route),
    );
  }
}
