import 'package:finance_planner/app/router/app_router.dart';
import 'package:finance_planner/core/dates/local_date.dart';
import 'package:finance_planner/core/widgets/app_card.dart';
import 'package:finance_planner/core/widgets/feedback.dart';
import 'package:finance_planner/core/widgets/list_widgets.dart';
import 'package:finance_planner/core/widgets/menu_group.dart';
import 'package:finance_planner/features/commitments/presentation/commitment_format.dart';
import 'package:finance_planner/features/documents/data/document_providers.dart';
import 'package:finance_planner/features/documents/domain/document_models.dart';
import 'package:finance_planner/features/documents/presentation/documents_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

String documentTitle(LedgerDocument doc) =>
    doc.merchant ?? 'Unnamed ${doc.kind.label.toLowerCase()}';

String _documentSubtitle(LedgerDocument doc) {
  final date = doc.documentDate == null
      ? 'No date'
      : formatShortDate(parseIsoDate(doc.documentDate!));
  return '$date · ${doc.kind.label}';
}

/// The documents attached to a commitment (contracts, bills, receipts), with
/// a way to attach more and to detach one. Detaching never deletes a document.
class CommitmentDocumentsSection extends ConsumerWidget {
  const CommitmentDocumentsSection({required this.commitmentId, super.key});

  final String commitmentId;

  Future<void> _attach(BuildContext context, WidgetRef ref) async {
    final picked = await showModalBottomSheet<LedgerDocument>(
      useRootNavigator: true,
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => _DocumentPicker(commitmentId: commitmentId),
    );
    if (picked == null || !context.mounted) return;
    final result = await ref
        .read(documentRepositoryProvider)
        .linkCommitment(picked.id, commitmentId);
    if (!context.mounted) return;
    final text = failureText(result);
    if (text != null) showMessage(context, text, kind: MessageKind.error);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final linked = ref.watch(commitmentDocumentsProvider(commitmentId));
    final docs = linked.asData?.value ?? const <LedgerDocument>[];
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionHeader(title: 'Documents'),
        if (linked.hasError)
          const AppCard(child: Text('Documents could not be loaded.')),
        if (docs.isNotEmpty)
          MenuGroup(
            dividerIndent: RowTile.dividerIndent,
            children: [
              for (final doc in docs)
                RowTile(
                  leading: IconTile(
                    icon: documentKindIcon(doc.kind),
                    color: scheme.primary,
                    size: 40,
                  ),
                  title: documentTitle(doc),
                  subtitle: _documentSubtitle(doc),
                  trailing: IconButton(
                    icon: const Icon(Icons.link_off),
                    tooltip: 'Detach',
                    onPressed: () => ref
                        .read(documentRepositoryProvider)
                        .unlinkCommitment(doc.id, commitmentId),
                  ),
                  onTap: () => context.push(AppRoutes.document(doc.id)),
                ),
            ],
          ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () => _attach(context, ref),
            icon: const Icon(Icons.attach_file),
            label: const Text('Attach a document'),
          ),
        ),
      ],
    );
  }
}

class _DocumentPicker extends ConsumerStatefulWidget {
  const _DocumentPicker({required this.commitmentId});

  final String commitmentId;

  @override
  ConsumerState<_DocumentPicker> createState() => _DocumentPickerState();
}

class _DocumentPickerState extends ConsumerState<_DocumentPicker> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final all = ref.watch(documentPickerProvider);
    final attached = {
      for (final d
          in ref
                  .watch(commitmentDocumentsProvider(widget.commitmentId))
                  .asData
                  ?.value ??
              const <LedgerDocument>[])
        d.id,
    };
    final needle = _query.trim().toLowerCase();
    final height = MediaQuery.sizeOf(context).height * 0.7;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: SizedBox(
          height: height,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: TextField(
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search),
                    hintText: 'Search your documents',
                  ),
                  onChanged: (value) => setState(() => _query = value),
                ),
              ),
              Expanded(
                child: all.when(
                  loading: () =>
                      const Center(child: CircularProgressIndicator()),
                  error: (e, s) => const Center(
                    child: Text('Documents could not be loaded.'),
                  ),
                  data: (docs) {
                    final offered = [
                      for (final d in docs)
                        if (!attached.contains(d.id) &&
                            (needle.isEmpty ||
                                documentTitle(
                                  d,
                                ).toLowerCase().contains(needle) ||
                                (d.documentNumber ?? '').toLowerCase().contains(
                                  needle,
                                )))
                          d,
                    ];
                    if (offered.isEmpty) {
                      return const Center(
                        child: Text('No documents to attach.'),
                      );
                    }
                    return ListView(
                      children: [
                        for (final d in offered)
                          ListTile(
                            leading: Icon(documentKindIcon(d.kind)),
                            title: Text(documentTitle(d)),
                            subtitle: Text(_documentSubtitle(d)),
                            onTap: () => Navigator.of(context).pop(d),
                          ),
                      ],
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
