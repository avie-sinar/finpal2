import 'package:finance_planner/core/dates/local_date.dart';
import 'package:finance_planner/core/money/money.dart';
import 'package:finance_planner/core/widgets/date_field.dart';
import 'package:finance_planner/core/widgets/field_errors.dart';
import 'package:finance_planner/features/documents/data/document_providers.dart';
import 'package:finance_planner/features/documents/domain/document_models.dart';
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
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              children: [
                for (final kind in DocumentKind.values)
                  ChoiceChip(
                    label: Text(kind.label),
                    selected: _kind == kind,
                    onSelected: (_) => setState(() => _kind = kind),
                  ),
              ],
            ),
            TextField(
              controller: _merchant,
              decoration: const InputDecoration(labelText: 'Merchant'),
              textCapitalization: TextCapitalization.words,
            ),
            TextField(
              controller: _number,
              decoration: const InputDecoration(labelText: 'Document number'),
            ),
            const SizedBox(height: 8),
            DateField(
              label: 'Document date',
              value: _date,
              placeholder: 'Not set',
              icon: Icons.event_outlined,
              onTap: _pickDate,
              onClear: () => setState(() => _date = null),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                for (final entry in [
                  ('Subtotal', _subtotal),
                  ('Tax', _tax),
                  ('Total', _total),
                ])
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: TextField(
                        controller: entry.$2,
                        decoration: InputDecoration(
                          labelText: '${entry.$1} ($_currency)',
                        ),
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        inputFormatters: amountFormatters,
                        onChanged: (_) => setState(() => _amountsError = null),
                      ),
                    ),
                  ),
              ],
            ),
            FieldErrorText(_amountsError),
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
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerRight,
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
