import 'package:finance_planner/app/router/app_router.dart';
import 'package:finance_planner/core/widgets/app_card.dart';
import 'package:finance_planner/core/widgets/feedback.dart';
import 'package:finance_planner/features/account/data/account_controller.dart';
import 'package:finance_planner/features/account/domain/account_models.dart';
import 'package:finance_planner/features/account/presentation/account_widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// The top of More: who is using the app. A guest until a Google account is
/// connected; the app works fully either way.
class AccountHeader extends ConsumerWidget {
  const AccountHeader({super.key});

  Future<void> _tap(
    BuildContext context,
    WidgetRef ref,
    AccountState state,
  ) async {
    switch (state.status) {
      case AccountStatus.initialising:
        return;
      case AccountStatus.notConnected:
        final problem = await ref.read(accountProvider.notifier).signIn();
        if (problem != null && context.mounted) showMessage(context, problem);
      case AccountStatus.connected ||
          AccountStatus.reconnecting ||
          AccountStatus.expired ||
          AccountStatus.needsDrivePermission ||
          AccountStatus.error:
        await context.push(AppRoutes.account);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(accountProvider);
    final textTheme = Theme.of(context).textTheme;
    final account = state.account;
    final guest = account == null && state.status != AccountStatus.initialising;

    final Widget content;
    if (guest) {
      // Signed out: a short invitation, like a card at the top of a profile.
      content = Column(
        children: [
          const AccountAvatar(radius: 30),
          const SizedBox(height: 12),
          Text('Guest', style: textTheme.titleMedium),
          const SizedBox(height: 2),
          Text(
            'Google account not connected',
            style: textTheme.bodySmall,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 4),
          Text(
            'Sign in to back up your data to Google Drive. The app works '
            'fully without it.',
            style: textTheme.bodySmall,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: state.isLoading
                  ? null
                  : () => _tap(context, ref, state),
              icon: const Icon(Icons.login),
              label: const Text('Sign in with Google'),
            ),
          ),
        ],
      );
    } else {
      final title = state.status == AccountStatus.initialising
          ? 'Checking Google account…'
          : account!.name;
      content = Row(
        children: [
          AccountAvatar(account: account, radius: 26),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: textTheme.titleMedium),
                if (account != null)
                  Text(
                    account.email,
                    style: textTheme.bodySmall,
                    overflow: TextOverflow.ellipsis,
                  ),
                if (account != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: AccountStatusChip(status: state.status),
                  ),
              ],
            ),
          ),
          if (state.isLoading)
            const SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          else
            const Icon(Icons.chevron_right),
        ],
      );
    }
    return AppCard(onTap: () => _tap(context, ref, state), child: content);
  }
}
