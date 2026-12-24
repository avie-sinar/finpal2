import 'package:finance_planner/app/router/app_router.dart';
import 'package:finance_planner/core/widgets/menu_group.dart';
import 'package:material_ui/material_ui.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: const [
          MenuGroup(
            children: [
              MenuTile(
                icon: Icons.palette_outlined,
                color: Color(0xFFA855F7),
                title: 'Appearance',
                subtitle: 'Theme, colours, density and text size',
                route: AppRoutes.appearance,
              ),
              MenuTile(
                icon: Icons.notifications_outlined,
                color: Color(0xFFF59E0B),
                title: 'Reminders',
                subtitle: 'When commitment reminders arrive',
                route: AppRoutes.reminders,
              ),
            ],
          ),
          SizedBox(height: 16),
          MenuGroup(
            children: [
              MenuTile(
                icon: Icons.backup_outlined,
                color: Color(0xFF3B82F6),
                title: 'Backup & restore',
                subtitle: 'Save everything to a file, or bring it back',
                route: AppRoutes.backup,
              ),
              MenuTile(
                icon: Icons.find_in_page_outlined,
                color: Color(0xFF22C55E),
                title: 'Check stored files',
                subtitle: 'Find receipts whose files are missing',
                route: AppRoutes.missingFiles,
              ),
            ],
          ),
          SizedBox(height: 16),
          MenuGroup(
            children: [
              MenuTile(
                icon: Icons.privacy_tip_outlined,
                color: Color(0xFF14B8A6),
                title: 'About & privacy',
                subtitle: 'Version, what is stored and what is shared',
                route: AppRoutes.about,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
