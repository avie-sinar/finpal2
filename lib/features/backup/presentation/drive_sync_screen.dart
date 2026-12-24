import 'package:finance_planner/app/router/app_router.dart';
import 'package:finance_planner/core/widgets/app_card.dart';
import 'package:finance_planner/core/widgets/feedback.dart';
import 'package:finance_planner/features/account/data/account_controller.dart';
import 'package:finance_planner/features/account/domain/account_models.dart';
import 'package:finance_planner/features/account/presentation/account_details_screen.dart';
import 'package:finance_planner/features/account/presentation/account_widgets.dart';
import 'package:finance_planner/features/backup/presentation/cloud_backup_section.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// More > Google Drive Sync. The account connection is shown here on its own;
/// whether data has been backed up is a separate matter.
class DriveSyncScreen extends ConsumerWidget {
  const DriveSyncScreen({super.key});

  Future<void> _run(
    BuildContext context,
    Future<String?> Function() action,
  ) async {
    final problem = await action();
    if (problem != null && context.mounted) showMessage(context, problem);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(accountProvider);
    final notifier = ref.read(accountProvider.notifier);
    final textTheme = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final account = state.account;

    final Widget body;
    if (state.status == AccountStatus.initialising) {
      body = const Center(child: CircularProgressIndicator());
    } else if (account == null) {
      body = ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Icon(Icons.cloud_outlined, size: 72, color: scheme.primary),
          const SizedBox(height: 16),
          Text(
            'Google Drive Sync',
            style: textTheme.headlineSmall,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 8),
          const Text(
            'Connect your Google account to back up and restore your '
            'financial data using Google Drive.',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 16),
          const _Benefit(
            Icons.devices_outlined,
            'Move to a new phone without losing your records.',
          ),
          const _Benefit(
            Icons.lock_outline,
            'Backups go to a hidden folder only this app can see.',
          ),
          const _Benefit(
            Icons.touch_app_outlined,
            'You decide when to back up and when to restore. Nothing '
            'happens automatically.',
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: state.isLoading
                ? null
                : () => _run(context, notifier.signIn),
            icon: const Icon(Icons.login),
            label: const Text('Sign in with Google'),
          ),
          const SizedBox(height: 12),
          Text(
            'The app works fully without a Google account.',
            style: textTheme.bodySmall,
            textAlign: TextAlign.center,
          ),
        ],
      );
    } else {
      body = ListView(
        padding: const EdgeInsets.all(16),
        children: [
          AppCard(
            onTap: () => context.push(AppRoutes.account),
            child: Row(
              children: [
                AccountAvatar(account: account),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(account.name, style: textTheme.titleMedium),
                      Text(account.email, style: textTheme.bodySmall),
                      const SizedBox(height: 4),
                      AccountStatusChip(status: state.status),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right),
              ],
            ),
          ),
          if (state.status == AccountStatus.needsDrivePermission) ...[
            const SizedBox(height: 12),
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Allow Google Drive', style: textTheme.titleMedium),
                  const SizedBox(height: 4),
                  const Text(
                    'You are signed in. To keep backups, this app needs '
                    'permission to use its own hidden folder in your Drive. It '
                    'cannot see any of your other files.',
                  ),
                  const SizedBox(height: 8),
                  FilledButton(
                    onPressed: () => _run(context, notifier.allowDrive),
                    child: const Text('Allow access'),
                  ),
                ],
              ),
            ),
          ],
          if (state.status == AccountStatus.expired) ...[
            const SizedBox(height: 12),
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Sign in again', style: textTheme.titleMedium),
                  const SizedBox(height: 4),
                  const Text(
                    'Google no longer accepts the earlier sign-in. Your data '
                    'and backups are untouched.',
                  ),
                  const SizedBox(height: 8),
                  FilledButton(
                    onPressed: () => _run(context, notifier.signIn),
                    child: const Text('Sign in with Google'),
                  ),
                ],
              ),
            ),
          ],
          if (state.status == AccountStatus.error) ...[
            const SizedBox(height: 12),
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(state.message ?? 'The account could not be checked.'),
                  const SizedBox(height: 8),
                  OutlinedButton(
                    onPressed: notifier.restore,
                    child: const Text('Try again'),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 12),
          const CloudBackupSection(),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: () => confirmAndDisconnect(context, ref),
            icon: const Icon(Icons.logout),
            label: const Text('Disconnect Google account'),
          ),
        ],
      );
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Google Drive Sync')),
      body: body,
    );
  }
}

class _Benefit extends StatelessWidget {
  const _Benefit(this.icon, this.text);

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20),
          const SizedBox(width: 12),
          Expanded(child: Text(text)),
        ],
      ),
    );
  }
}
