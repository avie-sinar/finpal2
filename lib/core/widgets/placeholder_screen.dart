import 'package:material_ui/material_ui.dart';

/// Honest stand-in for a feature that is scheduled for a later phase. It says
/// so on screen; it does not pretend to work.
class PlaceholderScreen extends StatelessWidget {
  const PlaceholderScreen({
    required this.title,
    required this.phase,
    required this.description,
    super.key,
  });

  final String title;
  final String phase;
  final String description;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.construction_outlined,
                size: 48,
                color: scheme.outline,
              ),
              const SizedBox(height: 16),
              Text('Coming in $phase', style: text.titleMedium),
              const SizedBox(height: 8),
              Text(
                description,
                textAlign: TextAlign.center,
                style: text.bodyMedium?.copyWith(color: scheme.outline),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
