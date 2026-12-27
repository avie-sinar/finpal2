import 'package:finance_planner/core/widgets/feedback.dart';
import 'package:finance_planner/features/documents/data/document_providers.dart';
import 'package:finance_planner/features/documents/domain/document_models.dart';
import 'package:finance_planner/features/documents/presentation/document_flag_widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

const Color _labelColor = Color(0xFF0EA5E9);

/// Asks for a label name. Resolves to null when cancelled.
Future<String?> askLabelName(
  BuildContext context, {
  required String title,
  String initial = '',
  String confirmLabel = 'Save',
}) {
  return showDialog<String>(
    context: context,
    builder: (_) =>
        _NameDialog(title: title, initial: initial, confirmLabel: confirmLabel),
  );
}

class _NameDialog extends StatefulWidget {
  const _NameDialog({
    required this.title,
    required this.initial,
    required this.confirmLabel,
  });

  final String title;
  final String initial;
  final String confirmLabel;

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final TextEditingController _name = TextEditingController(
    text: widget.initial,
  );

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        controller: _name,
        autofocus: true,
        maxLength: UserLabel.maxNameLength,
        textCapitalization: TextCapitalization.sentences,
        decoration: const InputDecoration(labelText: 'Label name'),
        onSubmitted: (value) => Navigator.of(context).pop(value),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_name.text),
          child: Text(widget.confirmLabel),
        ),
      ],
    );
  }
}

/// Chips for the built-in labels and the user's own ones, with a chip to
/// make a new label. Used when editing a document and when reviewing a scan.
class DocumentLabelsEditor extends ConsumerWidget {
  const DocumentLabelsEditor({
    required this.flags,
    required this.labelIds,
    required this.onFlagsChanged,
    required this.onLabelIdsChanged,
    super.key,
  });

  final Set<DocumentFlag> flags;
  final Set<String> labelIds;
  final ValueChanged<Set<DocumentFlag>> onFlagsChanged;
  final ValueChanged<Set<String>> onLabelIdsChanged;

  Future<void> _create(BuildContext context, WidgetRef ref) async {
    final name = await askLabelName(
      context,
      title: 'New label',
      confirmLabel: 'Add',
    );
    if (name == null || !context.mounted) return;
    final result = await ref.read(documentRepositoryProvider).createLabel(name);
    if (!context.mounted) return;
    result.when(
      ok: (label) => onLabelIdsChanged({...labelIds, label.id}),
      err: (failure) =>
          showMessage(context, failure.message, kind: MessageKind.error),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final own =
        ref.watch(documentLabelsProvider).asData?.value ?? const <UserLabel>[];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        DocumentFlagPicker(flags: flags, onChanged: onFlagsChanged),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final label in own)
              FilterChip(
                avatar: const Icon(
                  Icons.label_outline,
                  size: 18,
                  color: _labelColor,
                ),
                label: Text(label.name),
                selected: labelIds.contains(label.id),
                onSelected: (on) => onLabelIdsChanged(
                  on
                      ? {...labelIds, label.id}
                      : ({...labelIds}..remove(label.id)),
                ),
              ),
            ActionChip(
              avatar: const Icon(Icons.add, size: 18),
              label: const Text('New label'),
              onPressed: () => _create(context, ref),
            ),
          ],
        ),
      ],
    );
  }
}

/// Rename or delete the user's own labels.
Future<void> showManageLabelsSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => const _ManageLabelsSheet(),
  );
}

class _ManageLabelsSheet extends ConsumerWidget {
  const _ManageLabelsSheet();

  Future<void> _add(BuildContext context, WidgetRef ref) async {
    final name = await askLabelName(
      context,
      title: 'New label',
      confirmLabel: 'Add',
    );
    if (name == null || !context.mounted) return;
    final result = await ref.read(documentRepositoryProvider).createLabel(name);
    if (!context.mounted) return;
    result.when(
      ok: (_) {},
      err: (f) => showMessage(context, f.message, kind: MessageKind.error),
    );
  }

  Future<void> _rename(
    BuildContext context,
    WidgetRef ref,
    UserLabel label,
  ) async {
    final name = await askLabelName(
      context,
      title: 'Rename label',
      initial: label.name,
    );
    if (name == null || !context.mounted) return;
    final result = await ref
        .read(documentRepositoryProvider)
        .renameLabel(label.id, name);
    if (!context.mounted) return;
    result.when(
      ok: (_) {},
      err: (f) => showMessage(context, f.message, kind: MessageKind.error),
    );
  }

  Future<void> _delete(
    BuildContext context,
    WidgetRef ref,
    UserLabel label,
  ) async {
    final confirmed = await confirmAction(
      context,
      title: 'Delete this label?',
      message: label.documentCount == 0
          ? 'No document has it.'
          : 'It is taken off ${label.documentCount} '
                '${label.documentCount == 1 ? 'document' : 'documents'}. '
                'The documents are kept.',
      confirmLabel: 'Delete',
    );
    if (!confirmed || !context.mounted) return;
    // Stop filtering by a label that is about to disappear.
    final filter = ref.read(documentFilterProvider);
    if (filter.labelIds.contains(label.id)) {
      ref
          .read(documentFilterProvider.notifier)
          .set(
            filter.copyWith(labelIds: {...filter.labelIds}..remove(label.id)),
          );
    }
    await ref.read(documentRepositoryProvider).deleteLabel(label.id);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final labels =
        ref.watch(documentLabelsProvider).asData?.value ?? const <UserLabel>[];
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.7,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Your labels',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  FilledButton.tonalIcon(
                    onPressed: () => _add(context, ref),
                    icon: const Icon(Icons.add),
                    label: const Text('New'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            if (labels.isEmpty)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'No labels of your own yet. Make one, then put it on '
                  'documents to find them later.',
                  textAlign: TextAlign.center,
                ),
              )
            else
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final label in labels)
                      ListTile(
                        leading: const Icon(
                          Icons.label_outline,
                          color: _labelColor,
                        ),
                        title: Text(label.name),
                        subtitle: Text(
                          label.documentCount == 1
                              ? '1 document'
                              : '${label.documentCount} documents',
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              tooltip: 'Rename',
                              icon: const Icon(Icons.edit_outlined),
                              onPressed: () => _rename(context, ref, label),
                            ),
                            IconButton(
                              tooltip: 'Delete',
                              icon: const Icon(Icons.delete_outline),
                              onPressed: () => _delete(context, ref, label),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }
}

/// What to do to the labels of the selected documents.
class BulkLabelChange {
  const BulkLabelChange({
    required this.add,
    required this.flags,
    required this.labelIds,
  });

  /// True to put the labels on, false to take them off.
  final bool add;
  final Set<DocumentFlag> flags;
  final Set<String> labelIds;
}

/// Asks which labels to add to, or remove from, [count] documents.
Future<BulkLabelChange?> showBulkLabelsSheet(
  BuildContext context, {
  required int count,
}) {
  return showModalBottomSheet<BulkLabelChange>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _BulkLabelsSheet(count: count),
  );
}

class _BulkLabelsSheet extends ConsumerStatefulWidget {
  const _BulkLabelsSheet({required this.count});

  final int count;

  @override
  ConsumerState<_BulkLabelsSheet> createState() => _BulkLabelsSheetState();
}

class _BulkLabelsSheetState extends ConsumerState<_BulkLabelsSheet> {
  bool _add = true;
  Set<DocumentFlag> _flags = {};
  Set<String> _labelIds = {};

  @override
  Widget build(BuildContext context) {
    final own =
        ref.watch(documentLabelsProvider).asData?.value ?? const <UserLabel>[];
    final documents = widget.count == 1
        ? '1 document'
        : '${widget.count} documents';
    final nothing = _flags.isEmpty && _labelIds.isEmpty;
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          16,
          0,
          16,
          16 + MediaQuery.of(context).viewInsets.bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Labels for $documents',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 12),
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(
                  value: true,
                  icon: Icon(Icons.add),
                  label: Text('Add'),
                ),
                ButtonSegment(
                  value: false,
                  icon: Icon(Icons.remove),
                  label: Text('Remove'),
                ),
              ],
              selected: {_add},
              onSelectionChanged: (value) => setState(() => _add = value.first),
            ),
            const SizedBox(height: 16),
            DocumentFlagPicker(
              flags: _flags,
              onChanged: (value) => setState(() => _flags = value),
            ),
            if (own.isNotEmpty) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final label in own)
                    FilterChip(
                      avatar: const Icon(
                        Icons.label_outline,
                        size: 18,
                        color: _labelColor,
                      ),
                      label: Text(label.name),
                      selected: _labelIds.contains(label.id),
                      onSelected: (on) => setState(
                        () => _labelIds = on
                            ? {..._labelIds, label.id}
                            : ({..._labelIds}..remove(label.id)),
                      ),
                    ),
                ],
              ),
            ],
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: nothing
                    ? null
                    : () => Navigator.of(context).pop(
                        BulkLabelChange(
                          add: _add,
                          flags: _flags,
                          labelIds: _labelIds,
                        ),
                      ),
                child: Text(
                  _add ? 'Add to $documents' : 'Remove from $documents',
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
