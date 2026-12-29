import 'package:finance_planner/core/widgets/feedback.dart';
import 'package:finance_planner/core/widgets/list_widgets.dart';
import 'package:finance_planner/features/simulator/data/simulator_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Asks for a name and saves the changes being tried as a scenario.
Future<void> saveScenarioFlow(BuildContext context, WidgetRef ref) async {
  final name = await showDialog<String>(
    context: context,
    useRootNavigator: true,
    builder: (_) => const _SaveScenarioDialog(),
  );
  if (name == null || !context.mounted) return;
  final result = await ref
      .read(scenarioRepositoryProvider)
      .save(
        name: name,
        months: ref.read(simMonthsProvider),
        levers: ref.read(simLeversProvider),
      );
  if (!context.mounted) return;
  result.when(
    ok: (_) =>
        showMessage(context, 'Scenario saved.', kind: MessageKind.success),
    err: (failure) =>
        showMessage(context, failure.message, kind: MessageKind.error),
  );
}

/// The name dialog. It owns its text controller, so the controller lives as
/// long as the dialog's closing animation.
class _SaveScenarioDialog extends StatefulWidget {
  const _SaveScenarioDialog();

  @override
  State<_SaveScenarioDialog> createState() => _SaveScenarioDialogState();
}

class _SaveScenarioDialogState extends State<_SaveScenarioDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Save this scenario'),
    content: TextField(
      controller: _controller,
      autofocus: true,
      maxLength: 60,
      textCapitalization: TextCapitalization.sentences,
      decoration: const InputDecoration(labelText: 'Name'),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () => Navigator.of(context).pop(_controller.text),
        child: const Text('Save'),
      ),
    ],
  );
}

/// Lists the saved scenarios; tapping one loads it.
Future<void> showScenariosSheet(BuildContext context) =>
    showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => const _ScenariosSheet(),
    );

class _ScenariosSheet extends ConsumerWidget {
  const _ScenariosSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scenarios = ref.watch(savedScenariosProvider).asData?.value ?? [];
    final text = Theme.of(context).textTheme;
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.7,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text('Saved scenarios', style: text.titleLarge),
            ),
            if (scenarios.isEmpty)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'Nothing saved yet. Add a change, then use the save button '
                  'at the top.',
                ),
              )
            else
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final scenario in scenarios)
                      RowTile(
                        leading: const Icon(Icons.science_outlined),
                        title: scenario.name,
                        subtitle:
                            '${scenario.levers.length} '
                            '${scenario.levers.length == 1 ? 'change' : 'changes'}'
                            ', ${scenario.months} months',
                        onTap: () {
                          ref
                              .read(simLeversProvider.notifier)
                              .replaceAll(scenario.levers);
                          ref
                              .read(simMonthsProvider.notifier)
                              .set(scenario.months);
                          Navigator.of(context).pop();
                        },
                        trailing: IconButton(
                          icon: const Icon(Icons.delete_outline),
                          tooltip: 'Delete this scenario',
                          onPressed: () async {
                            final ok = await confirmAction(
                              context,
                              title: 'Delete this scenario?',
                              message: 'Your real records are not affected.',
                              confirmLabel: 'Delete',
                            );
                            if (!ok) return;
                            await ref
                                .read(scenarioRepositoryProvider)
                                .delete(scenario.id);
                          },
                        ),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
