import 'package:finance_planner/app/router/app_router.dart';
import 'package:finance_planner/core/dates/local_date.dart';
import 'package:finance_planner/core/money/money.dart';
import 'package:finance_planner/core/widgets/feedback.dart';
import 'package:finance_planner/core/widgets/money_text.dart';
import 'package:finance_planner/features/documents/data/document_providers.dart';
import 'package:finance_planner/features/documents/domain/document_models.dart';
import 'package:finance_planner/features/documents/presentation/document_editor_sheet.dart';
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
    final messenger = ScaffoldMessenger.of(context);
    final result = await repository.delete(documentId);
    if (!context.mounted) return;
    result.when(
      ok: (_) {
        context.pop();
        messenger
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: const Text('Document deleted'),
              action: SnackBarAction(
                label: 'Undo',
                onPressed: () => repository.restore(documentId),
              ),
            ),
          );
      },
      err: (failure) => showMessage(context, 'Could not delete the document.'),
    );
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
              IconButton(
                icon: const Icon(Icons.edit_outlined),
                tooltip: 'Edit',
                onPressed: () => showModalBottomSheet<void>(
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
            children: [
              _field('Type', doc.kind.label),
              _field('Merchant', doc.merchant),
              _field('Document number', doc.documentNumber),
              _field(
                'Date',
                doc.documentDate == null
                    ? null
                    : formatShortDate(parseIsoDate(doc.documentDate!)),
              ),
              _money('Subtotal', doc.subtotalMinor, doc.currencyCode),
              _money('Tax', doc.taxMinor, doc.currencyCode),
              _money('Total', doc.totalMinor, doc.currencyCode),
              _field('Text recognition', _ocrLabel(doc)),
              _field('Notes', doc.notes),
              const Divider(),
              _heading(context, 'Pages'),
              for (final page in data.pages)
                ListTile(
                  leading: const Icon(Icons.image_outlined),
                  title: Text('Page ${page.pageNo}'),
                  subtitle: Text(page.mimeType),
                ),
              const Divider(),
              _heading(context, 'Attached to'),
              if (data.linkedTransactions.isEmpty)
                const ListTile(title: Text('Not attached to a transaction')),
              for (final tx in data.linkedTransactions)
                ListTile(
                  leading: const Icon(Icons.link),
                  title: Text(tx.title),
                  subtitle: Text(formatShortDate(parseIsoDate(tx.occurredOn))),
                  trailing: MoneyText(
                    Money(tx.amountMinor, currencyCode: tx.currencyCode),
                  ),
                  onTap: () => context.push(AppRoutes.editTransaction(tx.id)),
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
        OcrStatus.done => doc.ocrConfidence == null
            ? 'Read automatically'
            : 'Read automatically (${doc.ocrConfidence}% confidence)',
        OcrStatus.failed => 'Failed',
        OcrStatus.manual => 'Entered by hand',
      };

  static Widget _field(String label, String? value) => ListTile(
        dense: true,
        title: Text(label),
        trailing: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 220),
          child: Text(value ?? '-', textAlign: TextAlign.end),
        ),
      );

  static Widget _money(String label, int? minor, String currency) => ListTile(
        dense: true,
        title: Text(label),
        trailing: minor == null
            ? const Text('-')
            : MoneyText(Money(minor, currencyCode: currency)),
      );

  static Widget _heading(BuildContext context, String text) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
        child: Text(text, style: Theme.of(context).textTheme.titleSmall),
      );
}
