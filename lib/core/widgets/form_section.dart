import 'package:finance_planner/core/widgets/app_card.dart';
import 'package:finance_planner/core/widgets/menu_group.dart';
import 'package:material_ui/material_ui.dart';

/// A card on a form with a coloured icon and a title, holding a group of
/// related fields. The fields keep their own spacing between them.
class FormSection extends StatelessWidget {
  const FormSection({
    required this.icon,
    required this.color,
    required this.title,
    required this.children,
    super.key,
  });

  final IconData icon;
  final Color color;
  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                IconTile(icon: icon, color: color, size: 32),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    title,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            ...children,
          ],
        ),
      ),
    );
  }
}
