/// What the review screen shows and the user confirms, and how it becomes a
/// document and a transaction. Pure Dart.
library;

import 'package:finance_planner/core/money/quantity.dart';
import 'package:finance_planner/features/documents/domain/document_models.dart';
import 'package:finance_planner/features/documents/domain/receipt_parser/parsed_receipt.dart';
import 'package:finance_planner/features/transactions/domain/ledger_transaction.dart';
import 'package:finance_planner/features/transactions/domain/transaction_input.dart';

/// Fields the review screen can flag for a second look.
enum DraftField {
  merchant,
  date,
  documentNumber,
  subtotal,
  tax,
  serviceCharge,
  rounding,
  total,
  paymentMethod,
  items,
}

/// Parser confidence below this marks a field "check".
const double checkBelowConfidence = 0.7;

class DraftItem {
  const DraftItem({
    required this.name,
    required this.quantityMilli,
    required this.unitPriceMinor,
    this.discountMinor = 0,
  });

  final String name;
  final int quantityMilli;
  final int unitPriceMinor;
  final int discountMinor;

  int get totalMinor => itemLineTotalMinor(
    quantityMilli: quantityMilli,
    unitPriceMinor: unitPriceMinor,
    discountMinor: discountMinor,
  );
}

/// The user-editable version of a parsed receipt.
class ReceiptDraft {
  const ReceiptDraft({
    required this.kind,
    required this.currencyCode,
    this.merchant,
    this.date,
    this.documentNumber,
    this.subtotalMinor,
    this.taxMinor,
    this.serviceChargeMinor,
    this.roundingMinor,
    this.totalMinor,
    this.paymentMethod,
    this.items = const <DraftItem>[],
    this.notes,
    this.ocrStatus = OcrStatus.done,
    this.ocrConfidence,
    this.flags = const <DocumentFlag>{},
    this.labelIds = const <String>{},
    this.warrantyUntil,
    this.returnBy,
  });

  final DocumentKind kind;
  final String currencyCode;
  final String? merchant;
  final DateTime? date;
  final String? documentNumber;
  final int? subtotalMinor;
  final int? taxMinor;
  final int? serviceChargeMinor;

  /// Signed.
  final int? roundingMinor;
  final int? totalMinor;
  final String? paymentMethod;
  final List<DraftItem> items;
  final String? notes;
  final OcrStatus ocrStatus;
  final int? ocrConfidence;
  final Set<DocumentFlag> flags;
  final Set<String> labelIds;
  final DateTime? warrantyUntil;
  final DateTime? returnBy;

  /// An empty draft for when no text could be read.
  factory ReceiptDraft.blank({
    required String currencyCode,
    OcrStatus ocrStatus = OcrStatus.failed,
  }) => ReceiptDraft(
    kind: DocumentKind.receipt,
    currencyCode: currencyCode,
    ocrStatus: ocrStatus,
  );

  /// Builds the first draft from parser output. Also reports which fields the
  /// user should check: those the parser left empty or was unsure about.
  static ({ReceiptDraft draft, Set<DraftField> check}) fromParsed(
    ParsedReceipt parsed, {
    required String currencyCode,
  }) {
    final check = <DraftField>{};
    void track(DraftField field, ParsedField<Object?>? value) {
      if (value == null || value.confidence < checkBelowConfidence) {
        check.add(field);
      }
    }

    track(DraftField.merchant, parsed.merchant);
    track(DraftField.date, parsed.date);
    track(DraftField.total, parsed.totalMinor);
    // Optional fields are only flagged when found but unsure.
    for (final (field, value) in <(DraftField, ParsedField<Object?>?)>[
      (DraftField.documentNumber, parsed.documentNumber),
      (DraftField.subtotal, parsed.subtotalMinor),
      (DraftField.tax, parsed.taxMinor),
      (DraftField.serviceCharge, parsed.serviceChargeMinor),
      (DraftField.rounding, parsed.roundingMinor),
      (DraftField.paymentMethod, parsed.paymentMethod),
    ]) {
      if (value != null && value.confidence < checkBelowConfidence) {
        check.add(field);
      }
    }
    // Items are always suggestions.
    if (parsed.items.isNotEmpty) check.add(DraftField.items);

    final core = <double>[
      parsed.totalMinor?.confidence ?? 0,
      parsed.date?.confidence ?? 0,
      parsed.merchant?.confidence ?? 0,
    ];
    final overall = (core.reduce((a, b) => a + b) / core.length * 100).round();

    final draft = ReceiptDraft(
      kind: _kindFor(parsed.kind.value),
      currencyCode: currencyCode,
      merchant: parsed.merchant?.value,
      date: parsed.date?.value == null
          ? null
          : DateTime(
              parsed.date!.value.year,
              parsed.date!.value.month,
              parsed.date!.value.day,
            ),
      documentNumber: parsed.documentNumber?.value,
      subtotalMinor: parsed.subtotalMinor?.value,
      taxMinor: parsed.taxMinor?.value,
      serviceChargeMinor: parsed.serviceChargeMinor?.value,
      roundingMinor: parsed.roundingMinor?.value,
      totalMinor: parsed.totalMinor?.value,
      paymentMethod: parsed.paymentMethod?.value,
      items: [
        for (final i in parsed.items)
          DraftItem(
            name: i.name,
            quantityMilli: i.quantityMilli,
            unitPriceMinor: i.unitPriceMinor,
            discountMinor: i.discountMinor,
          ),
      ],
      ocrStatus: OcrStatus.done,
      ocrConfidence: overall,
    );
    return (draft: draft, check: check);
  }

  static DocumentKind _kindFor(ParsedDocumentKind kind) => switch (kind) {
    ParsedDocumentKind.receipt => DocumentKind.receipt,
    ParsedDocumentKind.invoice => DocumentKind.invoice,
    ParsedDocumentKind.bill => DocumentKind.bill,
  };

  /// Sum of the item lines.
  int get itemsTotalMinor => items.fold(0, (sum, i) => sum + i.totalMinor);

  /// True when the items, plus rounding, add up exactly to the total. Only
  /// then are items allowed to define the transaction total.
  bool get itemsReconcile =>
      items.isNotEmpty &&
      totalMinor != null &&
      itemsTotalMinor + (roundingMinor ?? 0) == totalMinor;

  /// The stored document.
  DocumentInput toDocumentInput() => DocumentInput(
    kind: kind,
    merchant: merchant,
    documentNumber: documentNumber,
    documentDate: date,
    currencyCode: currencyCode,
    subtotalMinor: subtotalMinor,
    taxMinor: taxMinor,
    totalMinor: totalMinor,
    ocrStatus: ocrStatus,
    ocrConfidence: ocrConfidence,
    notes: notes,
    flags: flags,
    labelIds: labelIds,
    warrantyUntil: warrantyUntil,
    returnBy: returnBy,
  );

  /// The expense this receipt records.
  ///
  /// Items define the total only when they reconcile with it exactly;
  /// otherwise the printed total is used and the items are kept as detail.
  /// [fallbackDate] is used when no date was read.
  TransactionInput toTransactionInput({
    required String accountId,
    required DateTime fallbackDate,
    String? categoryId,
    int? exchangeRateMicro,
  }) {
    final itemInputs = [
      for (final i in items)
        ItemInput(
          name: i.name,
          quantityMilli: i.quantityMilli,
          unitPriceMinor: i.unitPriceMinor,
          discountMinor: i.discountMinor,
        ),
    ];
    final fromItems = itemsReconcile;
    return TransactionInput(
      title: (merchant ?? '').trim().isEmpty ? kind.label : merchant!.trim(),
      type: TxType.expense,
      occurredOn: date ?? fallbackDate,
      accountId: accountId,
      categoryId: categoryId,
      paymentMethod: paymentMethod,
      notes: (notes ?? '').trim().isEmpty ? null : notes!.trim(),
      totalMode: fromItems ? TotalMode.fromItems : TotalMode.manual,
      manualAmountMinor: totalMinor ?? 0,
      roundingAdjustmentMinor: fromItems ? (roundingMinor ?? 0) : 0,
      exchangeRateMicro: exchangeRateMicro,
      items: itemInputs,
    );
  }

  /// What to compare against existing documents.
  DuplicateQuery toDuplicateQuery(String contentHash) => DuplicateQuery(
    contentHash: contentHash,
    merchant: merchant,
    documentDate: date,
    totalMinor: totalMinor,
    documentNumber: documentNumber,
  );
}
