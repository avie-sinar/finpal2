import 'package:finance_planner/core/dates/local_date.dart';
import 'package:finance_planner/core/money/money.dart';
import 'package:finance_planner/core/widgets/date_field.dart';
import 'package:finance_planner/core/widgets/field_errors.dart';
import 'package:finance_planner/features/documents/data/document_providers.dart';
import 'package:finance_planner/features/documents/domain/document_models.dart';
import 'package:finance_planner/features/documents/presentation/document_flag_widgets.dart';
import 'package:finance_planner/features/documents/presentation/document_labels_editor.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Edits the details of a document (not its pages).
class DocumentEditorSheet extends ConsumerStatefulWidget {
  const DocumentEditorSheet({required this.document, super.key});

  final LedgerDocument document;

  @override
  ConsumerState<DocumentEditorSheet> createState() =>
      _DocumentEditorSheetState();
}

class _DocumentEditorSheetState extends ConsumerState<DocumentEditorSheet> {
  late final TextEditingController _merchant;
  late final TextEditingController _number;
  late final TextEditingController _subtotal;
  late final TextEditingController _tax;
  late final TextEditingController _total;
  late final TextEditingController _notes;
  late DocumentKind _kind;
  late Set<DocumentFlag> _flags;
  late Set<String> _labelIds;
  DateTime? _warrantyUntil;
  DateTime? _returnBy;
  DateTime? _date;
  String? _error;
  String? _amountsError;
  bool _busy = false;

  String get _currency => widget.document.currencyCode;

  @override
  void initState() {
    super.initState();
    final d = widget.document;
    _merchant = TextEditingController(text: d.merchant);
    _number = TextEditingController(text: d.documentNumber);
    _subtotal = TextEditingController(text: _plain(d.subtotalMinor));
    _tax = TextEditingController(text: _plain(d.taxMinor));
    _total = TextEditingController(text: _plain(d.totalMinor));
    _notes = TextEditingController(text: d.notes);
    _kind = d.kind;
    _flags = {...d.flags};
    _labelIds = {for (final l in d.labels) l.id};
    _warrantyUntil = d.warrantyUntil == null
        ? null
        : parseIsoDate(d.warrantyUntil!);
    _returnBy = d.returnBy == null ? null : parseIsoDate(d.returnBy!);
    _date = d.documentDate == null ? null : parseIsoDate(d.documentDate!);
  }

  @override
  void dispose() {
    for (final c in [_merchant, _number, _subtotal, _tax, _total, _notes]) {
      c.dispose();
    }
    super.dispose();
  }

  String _plain(int? minor) => minor == null
      ? ''
      : Money(minor, currencyCode: _currency).toDecimalString();

  /// Null for blank text; throws [FormatException] for anything else that
  /// is not a plain non-negative amount.
  int? _amount(String text) {
    if (text.trim().isEmpty) return null;
    final minor = Money.parse(text, currencyCode: _currency).minorUnits;
    if (minor < 0) throw const FormatException('negative');
    return minor;
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _date ?? now,
      firstDate: DateTime(2000),
      lastDate: DateTime(now.year + 1, 12, 31),
    );
    if (picked != null) setState(() => _date = dateOnly(picked));
  }

  Future<void> _save() async {
    final int? subtotal;
    final int? tax;
    final int? total;
    try {
      subtotal = _amount(_subtotal.text);
      tax = _amount(_tax.text);
      total = _amount(_total.text);
    } on FormatException {
      setState(() => _amountsError = 'Enter amounts as plain positive numbers');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _amountsError = null;
    });
    final d = widget.document;
    final result = await ref
        .read(documentRepositoryProvider)
        .update(
          d.id,
          DocumentInput(
            kind: _kind,
            merchant: _merchant.text,
            documentNumber: _number.text,
            documentDate: _date,
            currencyCode: d.currencyCode,
            subtotalMinor: subtotal,
            taxMinor: tax,
            totalMinor: total,
            ocrStatus: d.ocrStatus,
            ocrConfidence: d.ocrConfidence,
            notes: _notes.text,
            flags: _flags,
            labelIds: _labelIds,
            warrantyUntil: _warrantyUntil,
            returnBy: _returnBy,
          ),
        );
    if (!mounted) return;
    result.when(
      ok: (_) => Navigator.of(context).pop(),
      err: (failure) => setState(() {
        _busy = false;
        _error = failure.message;
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final amountFormatters = [
      FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
    ];
    final scheme = Theme.of(context).colorScheme;
    final label = Theme.of(
      context,
    ).textTheme.labelLarge?.copyWith(color: scheme.onSurfaceVariant);
    return Padding(
      padding: EdgeInsets.only(
        left: 16,
        right: 16,
        bottom: MediaQuery.of(context).viewInsets.bottom + 16,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Edit document',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 16),
            Text('Type', style: label),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final kind in DocumentKind.values)
                  ChoiceChip(
                    label: Text(kind.label),
                    selected: _kind == kind,
                    onSelected: (_) => setState(() => _kind = kind),
                  ),
              ],
            ),
            const SizedBox(height: 20),
            Text('Labels', style: label),
            const SizedBox(height: 8),
            DocumentLabelsEditor(
              flags: _flags,
              labelIds: _labelIds,
              onFlagsChanged: (value) => setState(() => _flags = value),
              onLabelIdsChanged: (value) => setState(() => _labelIds = value),
            ),
            DocumentDeadlineFields(
              flags: _flags,
              warrantyUntil: _warrantyUntil,
              returnBy: _returnBy,
              onWarrantyChanged: (v) => setState(() => _warrantyUntil = v),
              onReturnByChanged: (v) => setState(() => _returnBy = v),
            ),
            const SizedBox(height: 20),
            Text('Details', style: label),
            const SizedBox(height: 8),
            TextField(
              controller: _merchant,
              decoration: const InputDecoration(labelText: 'Merchant'),
              textCapitalization: TextCapitalization.words,
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _number,
              decoration: const InputDecoration(labelText: 'Document number'),
            ),
            const SizedBox(height: 12),
            DateField(
              label: 'Document date',
              value: _date,
              placeholder: 'Not set',
              icon: Icons.event_outlined,
              onTap: _pickDate,
              onClear: () => setState(() => _date = null),
            ),
            const SizedBox(height: 20),
            Text('Amounts in $_currency', style: label),
            const SizedBox(height: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final (index, entry) in [
                  ('Subtotal', _subtotal),
                  ('Tax', _tax),
                  ('Total', _total),
                ].indexed) ...[
                  if (index > 0) const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: entry.$2,
                      decoration: InputDecoration(labelText: entry.$1),
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      inputFormatters: amountFormatters,
                      onChanged: (_) => setState(() => _amountsError = null),
                    ),
                  ),
                ],
              ],
            ),
            FieldErrorText(_amountsError),
            const SizedBox(height: 12),
            TextField(
              controller: _notes,
              decoration: const InputDecoration(labelText: 'Notes'),
              maxLines: 3,
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: _busy ? null : _save,
                child: const Text('Save'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
