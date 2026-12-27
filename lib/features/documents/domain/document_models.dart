/// Domain types for the document library.
///
/// Money is in minor units of [LedgerDocument.currencyCode]. Dates are
/// calendar days stored as `YYYY-MM-DD`.
library;

import 'package:finance_planner/core/dates/local_date.dart';

enum DocumentKind {
  receipt('Receipt'),
  invoice('Invoice'),
  bill('Bill'),
  other('Other');

  const DocumentKind(this.label);
  final String label;

  static DocumentKind fromName(String name) => DocumentKind.values.firstWhere(
    (k) => k.name == name,
    orElse: () => DocumentKind.other,
  );
}

/// A label the user puts on a document so it can be found later. The [bit]
/// is what is stored, so it must never change or be reused.
enum DocumentFlag {
  tax(1, 'Tax', 'Needed for tax (deductible, relief or proof)'),
  returnPolicy(2, 'Return policy', 'Shows a return or refund policy'),
  warranty(4, 'Warranty', 'Has a warranty or guarantee'),
  split(8, 'Split', 'A bill shared with other people'),
  statement(16, 'Statement', 'A statement, not a single purchase'),
  favourite(32, 'Favourite', 'Keep it handy'),
  reimbursable(64, 'Reimbursable', 'To claim back from someone');

  const DocumentFlag(this.bit, this.label, this.hint);
  final int bit;
  final String label;
  final String hint;
}

/// How close a document's warranty or return deadline is.
enum DeadlineStatus { later, soon, passed }

/// How many days ahead a deadline counts as "soon".
const int deadlineSoonDays = 30;

/// A warranty or return-by date on a document.
class DocumentDeadline {
  const DocumentDeadline({required this.flag, required this.date});

  /// [DocumentFlag.warranty] or [DocumentFlag.returnPolicy].
  final DocumentFlag flag;
  final DateTime date;

  String get label => flag == DocumentFlag.warranty ? 'Warranty' : 'Return by';

  DeadlineStatus statusOn(DateTime today) {
    final day = DateTime(today.year, today.month, today.day);
    if (date.isBefore(day)) return DeadlineStatus.passed;
    final soon = DateTime(day.year, day.month, day.day + deadlineSoonDays);
    return date.isAfter(soon) ? DeadlineStatus.later : DeadlineStatus.soon;
  }
}

/// Packs flags into the stored number.
int flagsToMask(Iterable<DocumentFlag> flags) =>
    flags.fold(0, (mask, flag) => mask | flag.bit);

/// Unpacks the stored number; unknown bits are ignored.
Set<DocumentFlag> flagsFromMask(int mask) => {
  for (final flag in DocumentFlag.values)
    if (mask & flag.bit != 0) flag,
};

/// A label the user made. [documentCount] is how many documents have it.
class UserLabel {
  const UserLabel({
    required this.id,
    required this.name,
    this.documentCount = 0,
  });

  final String id;
  final String name;
  final int documentCount;

  /// Longest name allowed.
  static const int maxNameLength = 40;
}

enum OcrStatus {
  none,
  pending,
  done,
  failed,
  manual;

  static OcrStatus fromName(String name) => OcrStatus.values.firstWhere(
    (s) => s.name == name,
    orElse: () => OcrStatus.none,
  );
}

/// A document as shown in the library.
class LedgerDocument {
  const LedgerDocument({
    required this.id,
    required this.kind,
    required this.currencyCode,
    required this.ocrStatus,
    required this.pageCount,
    required this.linkedTransactionCount,
    required this.createdAt,
    this.merchant,
    this.documentNumber,
    this.documentDate,
    this.subtotalMinor,
    this.taxMinor,
    this.totalMinor,
    this.ocrConfidence,
    this.contentHash,
    this.notes,
    this.flags = const <DocumentFlag>{},
    this.labels = const <UserLabel>[],
    this.warrantyUntil,
    this.returnBy,
  });

  final String id;
  final DocumentKind kind;
  final String? merchant;
  final String? documentNumber;

  /// `YYYY-MM-DD`, or null when the date is unknown.
  final String? documentDate;
  final String currencyCode;
  final int? subtotalMinor;
  final int? taxMinor;
  final int? totalMinor;
  final OcrStatus ocrStatus;

  /// 0..100, null when OCR was not run.
  final int? ocrConfidence;
  final String? contentHash;
  final String? notes;
  final Set<DocumentFlag> flags;

  /// The user's own labels, by name.
  final List<UserLabel> labels;

  /// `YYYY-MM-DD`, set only with the matching flag.
  final String? warrantyUntil;
  final String? returnBy;
  final int pageCount;
  final int linkedTransactionCount;

  /// UTC epoch milliseconds.
  final int createdAt;

  /// The warranty and return dates this document has, soonest first.
  List<DocumentDeadline> get deadlines {
    final list = <DocumentDeadline>[
      if (warrantyUntil != null && flags.contains(DocumentFlag.warranty))
        DocumentDeadline(
          flag: DocumentFlag.warranty,
          date: parseIsoDate(warrantyUntil!),
        ),
      if (returnBy != null && flags.contains(DocumentFlag.returnPolicy))
        DocumentDeadline(
          flag: DocumentFlag.returnPolicy,
          date: parseIsoDate(returnBy!),
        ),
    ]..sort((a, b) => a.date.compareTo(b.date));
    return list;
  }
}

/// One page of a document and where its file lives (relative path).
class DocumentPageInfo {
  const DocumentPageInfo({
    required this.id,
    required this.pageNo,
    required this.fileId,
    required this.relativePath,
    required this.mimeType,
    this.thumbnailFileId,
    this.thumbnailPath,
    this.originalFileId,
    this.originalPath,
  });

  final String id;
  final int pageNo;

  /// The file shown for this page (the edited copy when there is one).
  final String fileId;
  final String relativePath;
  final String mimeType;
  final String? thumbnailFileId;
  final String? thumbnailPath;

  /// The untouched original, when [fileId] is an edited copy.
  final String? originalFileId;
  final String? originalPath;

  /// True when the page was edited and its original is kept.
  bool get isEdited => originalFileId != null;
}

/// A transaction a document is attached to.
class LinkedTransaction {
  const LinkedTransaction({
    required this.id,
    required this.title,
    required this.occurredOn,
    required this.amountMinor,
    required this.currencyCode,
  });

  final String id;
  final String title;
  final String occurredOn;
  final int amountMinor;
  final String currencyCode;
}

class DocumentDetail {
  const DocumentDetail({
    required this.document,
    required this.pages,
    required this.linkedTransactions,
  });

  final LedgerDocument document;
  final List<DocumentPageInfo> pages;
  final List<LinkedTransaction> linkedTransactions;
}

/// Editable fields of a document.
class DocumentInput {
  const DocumentInput({
    required this.kind,
    this.merchant,
    this.documentNumber,
    this.documentDate,
    this.currencyCode = 'MYR',
    this.subtotalMinor,
    this.taxMinor,
    this.totalMinor,
    this.ocrStatus = OcrStatus.none,
    this.ocrConfidence,
    this.notes,
    this.flags = const <DocumentFlag>{},
    this.labelIds = const <String>{},
    this.warrantyUntil,
    this.returnBy,
  });

  final DocumentKind kind;
  final String? merchant;
  final String? documentNumber;
  final DateTime? documentDate;
  final String currencyCode;
  final int? subtotalMinor;
  final int? taxMinor;
  final int? totalMinor;
  final OcrStatus ocrStatus;
  final int? ocrConfidence;
  final String? notes;
  final Set<DocumentFlag> flags;
  final Set<String> labelIds;

  /// Only kept while the matching flag is set.
  final DateTime? warrantyUntil;
  final DateTime? returnBy;
}

/// Which documents to show by their warranty and return dates.
enum DocumentExpiry {
  /// A deadline in the next [deadlineSoonDays] days.
  soon('Expiring soon'),

  /// A deadline already behind us.
  passed('Expired');

  const DocumentExpiry(this.label);
  final String label;
}

/// Search and filters for the library list.
class DocumentFilter {
  const DocumentFilter({
    this.query = '',
    this.kind,
    this.from,
    this.to,
    this.unlinkedOnly = false,
    this.flags = const <DocumentFlag>{},
    this.labelIds = const <String>{},
    this.expiry,
    this.limit = defaultLimit,
  });

  static const int defaultLimit = 50;

  final String query;
  final DocumentKind? kind;

  /// Inclusive bounds on the document date.
  final DateTime? from;
  final DateTime? to;

  /// Only documents not attached to any transaction.
  final bool unlinkedOnly;

  /// Only documents that carry every one of these flags.
  final Set<DocumentFlag> flags;

  /// Only documents that carry every one of these own labels.
  final Set<String> labelIds;
  final DocumentExpiry? expiry;
  final int limit;

  bool get isFiltered =>
      query.trim().isNotEmpty ||
      kind != null ||
      from != null ||
      to != null ||
      unlinkedOnly ||
      flags.isNotEmpty ||
      labelIds.isNotEmpty ||
      expiry != null;

  DocumentFilter copyWith({
    String? query,
    DocumentKind? kind,
    bool clearKind = false,
    DateTime? from,
    DateTime? to,
    bool clearDates = false,
    bool? unlinkedOnly,
    Set<DocumentFlag>? flags,
    Set<String>? labelIds,
    DocumentExpiry? expiry,
    bool clearExpiry = false,
    int? limit,
  }) => DocumentFilter(
    query: query ?? this.query,
    kind: clearKind ? null : (kind ?? this.kind),
    from: clearDates ? null : (from ?? this.from),
    to: clearDates ? null : (to ?? this.to),
    unlinkedOnly: unlinkedOnly ?? this.unlinkedOnly,
    flags: flags ?? this.flags,
    labelIds: labelIds ?? this.labelIds,
    expiry: clearExpiry ? null : (expiry ?? this.expiry),
    limit: limit ?? this.limit,
  );
}

/// What to compare against when checking for a duplicate.
class DuplicateQuery {
  const DuplicateQuery({
    this.contentHash,
    this.merchant,
    this.documentDate,
    this.totalMinor,
    this.documentNumber,
    this.excludeId,
  });

  final String? contentHash;
  final String? merchant;
  final DateTime? documentDate;
  final int? totalMinor;
  final String? documentNumber;

  /// A document to ignore (the one being edited).
  final String? excludeId;
}

enum DuplicateReason {
  /// The same file (identical SHA-256).
  sameFile('Same file'),

  /// Same document number from the same merchant.
  sameNumber('Same document number'),

  /// Same merchant, date and total.
  sameDetails('Same merchant, date and total');

  const DuplicateReason(this.label);
  final String label;
}

class DuplicateMatch {
  const DuplicateMatch(this.document, this.reason);

  final LedgerDocument document;
  final DuplicateReason reason;
}

/// Which stored file of a page is missing from the device.
enum MissingPart {
  page('Page image'),
  thumbnail('Thumbnail'),
  original('Original before editing');

  const MissingPart(this.label);
  final String label;
}

/// A file a document refers to that is not on the device any more.
class MissingFile {
  const MissingFile({
    required this.documentId,
    required this.kind,
    required this.pageNo,
    required this.part,
    this.merchant,
  });

  final String documentId;
  final DocumentKind kind;
  final String? merchant;
  final int pageNo;
  final MissingPart part;

  String get documentTitle => merchant ?? 'Unnamed ${kind.label.toLowerCase()}';
}
