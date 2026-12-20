/// Domain types for the document library.
///
/// Money is in minor units of [LedgerDocument.currencyCode]. Dates are
/// calendar days stored as `YYYY-MM-DD`.
library;

enum DocumentKind {
  receipt('Receipt'),
  invoice('Invoice'),
  bill('Bill'),
  other('Other');

  const DocumentKind(this.label);
  final String label;

  static DocumentKind fromName(String name) => DocumentKind.values
      .firstWhere((k) => k.name == name, orElse: () => DocumentKind.other);
}

enum OcrStatus {
  none,
  pending,
  done,
  failed,
  manual;

  static OcrStatus fromName(String name) => OcrStatus.values
      .firstWhere((s) => s.name == name, orElse: () => OcrStatus.none);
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
  final int pageCount;
  final int linkedTransactionCount;

  /// UTC epoch milliseconds.
  final int createdAt;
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
}

/// Search and filters for the library list.
class DocumentFilter {
  const DocumentFilter({
    this.query = '',
    this.kind,
    this.from,
    this.to,
    this.unlinkedOnly = false,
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
  final int limit;

  DocumentFilter copyWith({
    String? query,
    DocumentKind? kind,
    bool clearKind = false,
    DateTime? from,
    DateTime? to,
    bool clearDates = false,
    bool? unlinkedOnly,
    int? limit,
  }) =>
      DocumentFilter(
        query: query ?? this.query,
        kind: clearKind ? null : (kind ?? this.kind),
        from: clearDates ? null : (from ?? this.from),
        to: clearDates ? null : (to ?? this.to),
        unlinkedOnly: unlinkedOnly ?? this.unlinkedOnly,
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
