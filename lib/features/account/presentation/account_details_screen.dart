import 'package:finance_planner/core/widgets/app_card.dart';
import 'package:finance_planner/core/widgets/feedback.dart';
import 'package:finance_planner/features/account/data/account_controller.dart';
import 'package:finance_planner/features/account/domain/account_models.dart';
import 'package:finance_planner/features/account/presentation/account_widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// Asks before signing out, then does it. Returns whether the account was
/// disconnected.
Future<bool> confirmAndDisconnect(BuildContext context, WidgetRef ref) async {
  final confirmed = await confirmAction(
    context,
    title: 'Disconnect Google account?',
    message:
        'Your locally stored financial data and existing Google Drive '
        'backups will not be deleted.',
    confirmLabel: 'Disconnect',
  );
  if (!confirmed) return false;
  await ref.read(accountProvider.notifier).disconnect();
  return true;
}

/// Who is connected, and what the connection allows. Shows no tokens.
class AccountDetailsScreen extends ConsumerWidget {
  const AccountDetailsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(accountProvider);
    final account = state.account;
    final textTheme = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Google account')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (account == null)
            AppCard(
              child: Column(
                children: [
                  const AccountAvatar(radius: 36),
                  const SizedBox(height: 12),
                  Text('Guest', style: textTheme.titleLarge),
                  const Text('Google account not connected'),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: state.isLoading
                        ? null
                        : () async {
                            final problem = await ref
                                .read(accountProvider.notifier)
                                .signIn();
                            if (problem != null && context.mounted) {
                              showMessage(context, problem);
                            }
                          },
                    icon: const Icon(Icons.login),
                    label: const Text('Sign in with Google'),
                  ),
                ],
              ),
            )
          else ...[
            AppCard(
              child: Column(
                children: [
                  AccountAvatar(account: account, radius: 36),
                  const SizedBox(height: 12),
                  Text(account.name, style: textTheme.titleLarge),
                  Text(account.email),
                ],
              ),
            ),
            const SizedBox(height: 12),
            AppCard(
              child: Column(
                children: [
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Connection'),
                    trailing: AccountStatusChip(status: state.status),
                  ),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Google Drive permission'),
                    subtitle: const Text("Only this app's own hidden folder"),
                    trailing: Text(switch (state.status) {
                      AccountStatus.connected => 'Allowed',
                      AccountStatus.needsDrivePermission => 'Not allowed yet',
                      _ => 'Unknown',
                    }),
                  ),
                  if (state.message != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        state.message!,
                        style: textTheme.bodySmall?.copyWith(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            ..._actions(context, ref, state),
          ],
        ],
      ),
    );
  }

  List<Widget> _actions(
    BuildContext context,
    WidgetRef ref,
    AccountState state,
  ) {
    Future<void> run(Future<String?> Function() action) async {
      final problem = await action();
      if (problem != null && context.mounted) showMessage(context, problem);
    }

    final notifier = ref.read(accountProvider.notifier);
    return [
      if (state.status == AccountStatus.needsDrivePermission)
        FilledButton.icon(
          onPressed: () => run(notifier.allowDrive),
          icon: const Icon(Icons.cloud_outlined),
          label: const Text('Allow Google Drive access'),
        ),
      if (state.status == AccountStatus.expired)
        FilledButton.icon(
          onPressed: () => run(notifier.signIn),
          icon: const Icon(Icons.login),
          label: const Text('Sign in again'),
        ),
      if (state.status == AccountStatus.error)
        FilledButton.icon(
          onPressed: notifier.restore,
          icon: const Icon(Icons.refresh),
          label: const Text('Try again'),
        ),
      const SizedBox(height: 8),
      OutlinedButton.icon(
        onPressed: () async {
          final done = await confirmAndDisconnect(context, ref);
          if (done && context.mounted && context.canPop()) context.pop();
        },
        icon: const Icon(Icons.logout),
        label: const Text('Disconnect Google account'),
      ),
    ];
  }
}
