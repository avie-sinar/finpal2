import 'package:finance_planner/app/router/app_router.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        children: [
          ListTile(
            leading: const Icon(Icons.palette_outlined),
            title: const Text('Appearance'),
            subtitle: const Text('Theme, colours, density and text size'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.push(AppRoutes.appearance),
          ),
          ListTile(
            leading: const Icon(Icons.notifications_outlined),
            title: const Text('Reminders'),
            subtitle: const Text('When commitment reminders arrive'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.push(AppRoutes.reminders),
          ),
          ListTile(
            leading: const Icon(Icons.backup_outlined),
            title: const Text('Backup & restore'),
            subtitle: const Text('Save everything to a file, or bring it back'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.push(AppRoutes.backup),
          ),
          ListTile(
            leading: const Icon(Icons.find_in_page_outlined),
            title: const Text('Check stored files'),
            subtitle: const Text('Find receipts whose files are missing'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.push(AppRoutes.missingFiles),
          ),
        ],
      ),
    );
  }
}
