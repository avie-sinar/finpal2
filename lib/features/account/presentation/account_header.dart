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
    final String title;
    final String? subtitle;
    switch (state.status) {
      case AccountStatus.initialising:
        title = 'Checking Google account…';
        subtitle = null;
      case AccountStatus.notConnected:
        title = 'Guest';
        subtitle = 'Google account not connected';
      case AccountStatus.connected ||
          AccountStatus.reconnecting ||
          AccountStatus.expired ||
          AccountStatus.needsDrivePermission ||
          AccountStatus.error:
        title = account?.name ?? 'Guest';
        subtitle = account?.email ?? 'Google account not connected';
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: AppCard(
        onTap: () => _tap(context, ref, state),
        child: Row(
          children: [
            AccountAvatar(account: account, radius: 26),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: textTheme.titleMedium),
                  if (subtitle != null)
                    Text(
                      subtitle,
                      style: textTheme.bodySmall,
                      overflow: TextOverflow.ellipsis,
                    ),
                  if (account != null &&
                      state.status != AccountStatus.initialising)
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
        ),
      ),
    );
  }
}
