import 'package:finance_planner/app/router/app_router.dart';
import 'package:finance_planner/core/widgets/menu_group.dart';
import 'package:finance_planner/features/account/data/account_controller.dart';
import 'package:finance_planner/features/account/domain/account_models.dart';
import 'package:finance_planner/features/account/presentation/account_header.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// More: the account at the top, then everything else in a few grouped cards,
/// each row with a coloured icon, a title and a short description.
class MoreScreen extends ConsumerWidget {
  const MoreScreen({super.key});

  static String _driveSubtitle(AccountStatus status) => switch (status) {
    AccountStatus.connected => 'Back up and restore with Google Drive',
    AccountStatus.notConnected => 'Sign in to enable backup',
    AccountStatus.initialising ||
    AccountStatus.reconnecting => 'Checking your Google account…',
    AccountStatus.expired => 'Sign in again to keep backing up',
    AccountStatus.needsDrivePermission => 'Allow Drive access to back up',
    AccountStatus.error => 'Your account could not be checked',
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(accountProvider.select((a) => a.status));
    final needsAttention =
        status == AccountStatus.expired ||
        status == AccountStatus.needsDrivePermission ||
        status == AccountStatus.error;
    return Scaffold(
      appBar: AppBar(title: const Text('More')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          const AccountHeader(),
          const SizedBox(height: 16),
          MenuGroup(
            children: [
              MenuTile(
                icon: Icons.cloud_outlined,
                color: const Color(0xFF14B8A6),
                title: 'Google Drive Sync',
                subtitle: _driveSubtitle(status),
                attention: needsAttention,
                route: AppRoutes.driveSync,
              ),
            ],
          ),
          const SizedBox(height: 16),
          const MenuGroup(
            children: [
              MenuTile(
                icon: Icons.account_balance_wallet_outlined,
                color: Color(0xFF3B82F6),
                title: 'Planner',
                subtitle: 'Plan the month ahead',
                route: AppRoutes.planner,
              ),
              MenuTile(
                icon: Icons.calendar_month_outlined,
                color: Color(0xFF6366F1),
                title: 'Financial calendar',
                subtitle: 'Dues, income and spending by day',
                route: AppRoutes.calendar,
              ),
              MenuTile(
                icon: Icons.flag_outlined,
                color: Color(0xFF14B8A6),
                title: 'Savings goals',
                subtitle: 'Save towards something, track the progress',
                route: AppRoutes.savings,
              ),
              MenuTile(
                icon: Icons.science_outlined,
                color: Color(0xFF8B5CF6),
                title: 'What-if simulator',
                subtitle: 'Try a change and see how your balance would differ',
                route: AppRoutes.simulator,
              ),
              MenuTile(
                icon: Icons.calculate_outlined,
                color: Color(0xFF0EA5E9),
                title: 'Calculators',
                subtitle: 'Loans, interest, EPF and savings goals',
                route: AppRoutes.calculators,
              ),
              MenuTile(
                icon: Icons.savings_outlined,
                color: Color(0xFF10B981),
                title: 'Recurring income',
                subtitle: 'Salary, rent and other regular income',
                route: AppRoutes.incomes,
              ),
              MenuTile(
                icon: Icons.pie_chart_outline,
                color: Color(0xFFF59E0B),
                title: 'Budgets',
                subtitle: 'Spending limits per category',
                route: AppRoutes.budgets,
              ),
              MenuTile(
                icon: Icons.bar_chart_outlined,
                color: Color(0xFFA855F7),
                title: 'Reports',
                subtitle: 'Charts, comparisons and exports',
                route: AppRoutes.reports,
              ),
            ],
          ),
          const SizedBox(height: 16),
          const MenuGroup(
            children: [
              MenuTile(
                icon: Icons.account_balance_outlined,
                color: Color(0xFF22C55E),
                title: 'Accounts',
                subtitle: 'Cash, banks, cards and wallets',
                route: AppRoutes.accounts,
              ),
              MenuTile(
                icon: Icons.category_outlined,
                color: Color(0xFFEC4899),
                title: 'Categories',
                subtitle: 'Create, edit or hide categories',
                route: AppRoutes.categories,
              ),
            ],
          ),
          const SizedBox(height: 16),
          const MenuGroup(
            children: [
              MenuTile(
                icon: Icons.settings_outlined,
                color: Color(0xFF64748B),
                title: 'Settings',
                subtitle: 'Appearance, reminders, backup',
                route: AppRoutes.settings,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
