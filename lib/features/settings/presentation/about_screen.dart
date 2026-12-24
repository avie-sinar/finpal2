import 'package:finance_planner/core/widgets/app_card.dart';
import 'package:finance_planner/features/backup/data/backup_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// One plain statement about data, shown on the About & privacy screen.
class PrivacyPoint {
  const PrivacyPoint(this.icon, this.title, this.text);

  final IconData icon;
  final String title;
  final String text;
}

/// What the app does with the user's data. Kept as data so a test can check
/// it still says what the app does.
const List<PrivacyPoint> privacyPoints = [
  PrivacyPoint(
    Icons.phone_android_outlined,
    'Your data stays on this phone',
    'Transactions, accounts, commitments, budgets, plans and receipt files '
        'are stored on this device only. There is no Finance Planner server '
        'and no account with us.',
  ),
  PrivacyPoint(
    Icons.document_scanner_outlined,
    'Receipts are read on the phone',
    'Text is read from receipts by Google ML Kit running on the device. '
        'Receipt images and text are not sent anywhere for reading.',
  ),
  PrivacyPoint(
    Icons.cloud_outlined,
    'Google Drive is optional',
    'If you sign in with Google, the app can save a backup to a hidden '
        'folder in your own Google Drive that only this app can open. Backups '
        'happen only when you choose, and signing in never changes or '
        'restores your data. Drive backups are not password-protected: they '
        'are protected by your Google account.',
  ),
  PrivacyPoint(
    Icons.ios_share_outlined,
    'Sharing is your choice',
    'Receipts, reports and backup files leave the app only when you use '
        'Share or Export and pick where they go.',
  ),
  PrivacyPoint(
    Icons.visibility_off_outlined,
    'No tracking',
    'No analytics, advertising or crash-reporting services are built in. '
        'The app does not write amounts, names or file contents to logs.',
  ),
  PrivacyPoint(
    Icons.lock_outline,
    'What the app asks permission for',
    'Camera and photos to scan or import receipts, notifications for '
        'commitment reminders and budget alerts, and a Google account only if '
        'you choose to use Drive backup.',
  ),
];

/// Settings > About & privacy.
class AboutScreen extends ConsumerWidget {
  const AboutScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final textTheme = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final readVersion = ref.watch(appVersionProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('About & privacy')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          AppCard(
            child: Column(
              children: [
                Icon(
                  Icons.account_balance_wallet_outlined,
                  size: 40,
                  color: scheme.primary,
                ),
                const SizedBox(height: 8),
                Text('Finance Planner', style: textTheme.titleLarge),
                const SizedBox(height: 4),
                FutureBuilder<String?>(
                  future: readVersion(),
                  builder: (context, snapshot) {
                    final version = snapshot.data;
                    return Text(
                      version == null ? ' ' : 'Version $version',
                      style: textTheme.bodySmall,
                    );
                  },
                ),
                const SizedBox(height: 8),
                Text(
                  'Personal finance, receipts and commitments, kept on your '
                  'phone.',
                  style: textTheme.bodyMedium,
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          AppCard(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(
              children: [
                for (final point in privacyPoints)
                  ListTile(
                    leading: Icon(point.icon, color: scheme.primary),
                    title: Text(point.title),
                    subtitle: Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(point.text),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          OutlinedButton.icon(
            onPressed: () => showLicensePage(
              context: context,
              applicationName: 'Finance Planner',
            ),
            icon: const Icon(Icons.article_outlined),
            label: const Text('Open-source licences'),
          ),
        ],
      ),
    );
  }
}
