import 'package:finance_planner/app/router/app_router.dart';
import 'package:finance_planner/features/documents/data/document_providers.dart';
import 'package:finance_planner/features/documents/presentation/documents_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// Lists stored files that records refer to but that are gone from the
/// device, for example after the app's data was cleared. Nothing is changed
/// here: the user decides whether to restore a backup or delete the document.
class MissingFilesScreen extends ConsumerWidget {
  const MissingFilesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final missing = ref.watch(missingFilesProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Missing files'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Check again',
            onPressed: () => ref.invalidate(missingFilesProvider),
          ),
        ],
      ),
      body: missing.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, s) =>
            const Center(child: Text('The files could not be checked.')),
        data: (items) {
          if (items.isEmpty) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(32),
                child: Text(
                  'All files are present.',
                  textAlign: TextAlign.center,
                ),
              ),
            );
          }
          return ListView(
            children: [
              const Padding(
                padding: EdgeInsets.all(16),
                child: Text(
                  'These documents refer to files that are no longer on this '
                  'device. Open one to delete it, or restore your data from '
                  'a backup.',
                ),
              ),
              for (final item in items)
                ListTile(
                  leading: Icon(
                    documentKindIcon(item.kind),
                    color: Theme.of(context).colorScheme.error,
                  ),
                  title: Text(item.documentTitle),
                  subtitle: Text('Page ${item.pageNo} · ${item.part.label}'),
                  onTap: () =>
                      context.push(AppRoutes.document(item.documentId)),
                ),
            ],
          );
        },
      ),
    );
  }
}
