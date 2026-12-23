import 'package:finance_planner/features/account/domain/account_models.dart';
import 'package:material_ui/material_ui.dart';

/// A round picture of the account, or a neutral person icon when there is no
/// account or the picture cannot be loaded.
class AccountAvatar extends StatelessWidget {
  const AccountAvatar({this.account, this.radius = 24, super.key});

  final GoogleAccount? account;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fallback = Icon(
      Icons.person_outline,
      size: radius,
      color: scheme.onSecondaryContainer,
    );
    final url = account?.photoUrl;
    return CircleAvatar(
      radius: radius,
      backgroundColor: scheme.secondaryContainer,
      child: url == null || url.isEmpty
          ? fallback
          : ClipOval(
              child: Image.network(
                url,
                width: radius * 2,
                height: radius * 2,
                fit: BoxFit.cover,
                errorBuilder: (context, error, stack) => fallback,
              ),
            ),
    );
  }
}

/// A short phrase for the account's state.
String accountStatusLabel(AccountStatus status) => switch (status) {
  AccountStatus.initialising => 'Checking…',
  AccountStatus.notConnected => 'Not connected',
  AccountStatus.connected => 'Connected',
  AccountStatus.reconnecting => 'Reconnecting…',
  AccountStatus.expired => 'Sign-in expired',
  AccountStatus.needsDrivePermission => 'Drive access needed',
  AccountStatus.error => 'Could not be checked',
};

/// A small coloured status with its words.
class AccountStatusChip extends StatelessWidget {
  const AccountStatusChip({required this.status, super.key});

  final AccountStatus status;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (icon, color) = switch (status) {
      AccountStatus.connected => (Icons.check_circle, scheme.primary),
      AccountStatus.initialising ||
      AccountStatus.reconnecting => (Icons.sync, scheme.onSurfaceVariant),
      AccountStatus.notConnected => (Icons.cloud_off, scheme.onSurfaceVariant),
      AccountStatus.expired ||
      AccountStatus.needsDrivePermission ||
      AccountStatus.error => (Icons.warning_amber_rounded, scheme.error),
    };
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 16, color: color),
        const SizedBox(width: 4),
        Text(
          accountStatusLabel(status),
          style: Theme.of(
            context,
          ).textTheme.labelMedium?.copyWith(color: color),
        ),
      ],
    );
  }
}
