import 'dart:io';

import 'package:finance_planner/app/router/app_router.dart';
import 'package:finance_planner/core/dates/local_date.dart';
import 'package:finance_planner/core/money/money.dart';
import 'package:finance_planner/core/widgets/app_card.dart';
import 'package:finance_planner/core/widgets/feedback.dart';
import 'package:finance_planner/core/widgets/list_widgets.dart';
import 'package:finance_planner/core/widgets/menu_group.dart';
import 'package:finance_planner/core/widgets/money_text.dart';
import 'package:finance_planner/features/documents/data/document_exporter.dart';
import 'package:finance_planner/features/documents/data/document_providers.dart';
import 'package:finance_planner/features/documents/domain/document_models.dart';
import 'package:finance_planner/features/documents/presentation/document_editor_sheet.dart';
import 'package:finance_planner/features/documents/presentation/document_flag_widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

class DocumentDetailScreen extends ConsumerWidget {
  const DocumentDetailScreen({required this.documentId, super.key});

  final String documentId;

  Future<void> _delete(BuildContext context, WidgetRef ref) async {
    final confirmed = await confirmAction(
      context,
      title: 'Delete document?',
      message: 'The transactions it is attached to are kept.',
      confirmLabel: 'Delete',
    );
    if (!confirmed || !context.mounted) return;
    final repository = ref.read(documentRepositoryProvider);
    final say = MessageSender.of(context);
    final result = await repository.delete(documentId);
    if (!context.mounted) return;
    result.when(
      ok: (_) {
        context.pop();
        say.show(
          'Document deleted',
          actionLabel: 'Undo',
          onAction: () => repository.restore(documentId),
        );
      },
      err: (failure) => showMessage(
        context,
        'Could not delete the document.',
        kind: MessageKind.error,
      ),
    );
  }

  /// Shares copies of the document; the app's own files are never handed out.
  Future<void> _share(
    BuildContext context,
    WidgetRef ref,
    DocumentDetail detail, {
    required bool asPdf,
  }) async {
    final exporter = await ref.read(documentExporterProvider.future);
    final sharer = ref.read(fileSharerProvider);
    var files = <File>[];
    try {
      files = asPdf
          ? [await exporter.exportPdf(detail)]
          : await exporter.exportImages(detail);
      await sharer.shareFiles(files);
    } on FormatException {
      if (context.mounted) {
        showMessage(
          context,
          'This page type cannot be put in a PDF. Share the images instead.',
        );
      }
    } on Object {
      if (context.mounted) {
        showMessage(
          context,
          'Could not share the document.',
          kind: MessageKind.error,
        );
      }
    } finally {
      await exporter.cleanUp(files);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final detail = ref.watch(documentDetailProvider(documentId));
    return detail.when(
      loading: () => Scaffold(
        appBar: AppBar(),
        body: const Center(child: CircularProgressIndicator()),
      ),
      error: (error, stack) => Scaffold(
        appBar: AppBar(),
        body: const Center(child: Text('The document could not be loaded.')),
      ),
      data: (data) {
        if (data == null) {
          return Scaffold(
            appBar: AppBar(),
            body: const Center(child: Text('This document no longer exists.')),
          );
        }
        final doc = data.document;
        return Scaffold(
          appBar: AppBar(
            title: Text(doc.merchant ?? doc.kind.label),
            actions: [
              PopupMenuButton<bool>(
                icon: const Icon(Icons.share_outlined),
                tooltip: 'Share',
                onSelected: (asPdf) => _share(context, ref, data, asPdf: asPdf),
                itemBuilder: (_) => const [
                  PopupMenuItem(value: true, child: Text('Share as PDF')),
                  PopupMenuItem(value: false, child: Text('Share images')),
                ],
              ),
              IconButton(
                icon: Icon(
                  doc.flags.contains(DocumentFlag.favourite)
                      ? Icons.star
                      : Icons.star_outline,
                ),
                color: doc.flags.contains(DocumentFlag.favourite)
                    ? documentFlagColor(DocumentFlag.favourite)
                    : null,
                tooltip: 'Favourite',
                onPressed: () =>
                    ref.read(documentRepositoryProvider).setFlags(doc.id, {
                      ...doc.flags.difference({DocumentFlag.favourite}),
                      if (!doc.flags.contains(DocumentFlag.favourite))
                        DocumentFlag.favourite,
                    }),
              ),
              IconButton(
                icon: const Icon(Icons.edit_outlined),
                tooltip: 'Edit',
                onPressed: () => showModalBottomSheet<void>(
                  useRootNavigator: true,
                  context: context,
                  isScrollControlled: true,
                  showDragHandle: true,
                  builder: (_) => DocumentEditorSheet(document: doc),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.delete_outline),
                tooltip: 'Delete',
                onPressed: () => _delete(context, ref),
              ),
            ],
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            children: [
              MenuGroup(
                dividerIndent: 16,
                children: [
                  InfoRow(label: 'Type', value: doc.kind.label),
                  InfoRow(label: 'Merchant', value: doc.merchant),
                  InfoRow(label: 'Document number', value: doc.documentNumber),
                  InfoRow(
                    label: 'Date',
                    value: doc.documentDate == null
                        ? null
                        : formatShortDate(parseIsoDate(doc.documentDate!)),
                  ),
                  _money('Subtotal', doc.subtotalMinor, doc.currencyCode),
                  _money('Tax', doc.taxMinor, doc.currencyCode),
                  _money('Total', doc.totalMinor, doc.currencyCode),
                  InfoRow(
                    label: 'Labels',
                    value: doc.flags.isEmpty && doc.labels.isEmpty
                        ? null
                        : [
                            for (final flag in DocumentFlag.values)
                              if (doc.flags.contains(flag)) flag.label,
                            for (final label in doc.labels) label.name,
                          ].join(', '),
                  ),
                  for (final deadline in doc.deadlines)
                    InfoRow(
                      label: deadline.flag == DocumentFlag.warranty
                          ? 'Warranty until'
                          : 'Return by',
                      trailing: Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(text: formatShortDate(deadline.date)),
                            if (deadline.statusOn(DateTime.now()) !=
                                DeadlineStatus.later)
                              TextSpan(
                                text:
                                    deadline.statusOn(DateTime.now()) ==
                                        DeadlineStatus.soon
                                    ? '  Soon'
                                    : '  Ended',
                                style: TextStyle(
                                  color: deadlineColor(
                                    context,
                                    deadline.statusOn(DateTime.now()),
                                  ),
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                          ],
                        ),
                        textAlign: TextAlign.end,
                        style: Theme.of(context).textTheme.bodyLarge,
                      ),
                    ),
                  InfoRow(label: 'Text recognition', value: _ocrLabel(doc)),
                  InfoRow(label: 'Notes', value: doc.notes),
                ],
              ),
              const SectionHeader(title: 'Pages'),
              MenuGroup(
                dividerIndent: RowTile.dividerIndent,
                children: [
                  for (final page in data.pages) _PageTile(page: page),
                ],
              ),
              const SectionHeader(title: 'Attached to'),
              if (data.linkedTransactions.isEmpty)
                const AppCard(child: Text('Not attached to a transaction'))
              else
                MenuGroup(
                  dividerIndent: RowTile.dividerIndent,
                  children: [
                    for (final tx in data.linkedTransactions)
                      RowTile(
                        leading: IconTile(
                          icon: Icons.link,
                          color: Theme.of(context).colorScheme.primary,
                          size: 40,
                        ),
                        title: tx.title,
                        subtitle: formatShortDate(parseIsoDate(tx.occurredOn)),
                        trailing: MoneyText(
                          Money(tx.amountMinor, currencyCode: tx.currencyCode),
                        ),
                        onTap: () =>
                            context.push(AppRoutes.editTransaction(tx.id)),
                      ),
                  ],
                ),
            ],
          ),
        );
      },
    );
  }

  static String _ocrLabel(LedgerDocument doc) => switch (doc.ocrStatus) {
    OcrStatus.none => 'Not run',
    OcrStatus.pending => 'In progress',
    OcrStatus.done =>
      doc.ocrConfidence == null
          ? 'Read automatically'
          : 'Read automatically (${doc.ocrConfidence}% confidence)',
    OcrStatus.failed => 'Failed',
    OcrStatus.manual => 'Entered by hand',
  };

  static Widget _money(String label, int? minor, String currency) => InfoRow(
    label: label,
    value: minor == null ? '-' : null,
    trailing: minor == null
        ? null
        : MoneyText(Money(minor, currencyCode: currency)),
  );
}

/// A page row with a thumbnail; tapping opens the page full screen.
class _PageTile extends ConsumerWidget {
  const _PageTile({required this.page});

  final DocumentPageInfo page;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final store = ref.watch(fileStoreProvider).value;
    final file = store?.resolve(page.thumbnailPath ?? page.relativePath);
    return RowTile(
      leading: ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: SizedBox(
          width: 40,
          height: 40,
          child: file == null
              ? const Icon(Icons.image_outlined)
              : Image.file(
                  file,
                  fit: BoxFit.cover,
                  cacheWidth: 144,
                  errorBuilder: (context, error, stack) =>
                      const Icon(Icons.broken_image_outlined),
                ),
        ),
      ),
      title: 'Page ${page.pageNo}',
      subtitle: page.isEdited ? 'Edited (original kept)' : page.mimeType,
      onTap: store == null
          ? null
          : () => showDialog<void>(
              context: context,
              builder: (_) => Dialog.fullscreen(
                child: Stack(
                  children: [
                    InteractiveViewer(
                      maxScale: 6,
                      child: Center(
                        child: Image.file(store.resolve(page.relativePath)),
                      ),
                    ),
                    SafeArea(
                      child: Align(
                        alignment: Alignment.topRight,
                        child: IconButton(
                          icon: const Icon(Icons.close),
                          tooltip: 'Close',
                          onPressed: () => Navigator.of(context).pop(),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
    );
  }
}
