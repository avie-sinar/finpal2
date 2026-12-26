import 'package:drift/drift.dart';
import 'package:finance_planner/core/database/app_database.dart';
import 'package:finance_planner/core/database/tables/common.dart';
import 'package:finance_planner/core/dates/local_date.dart';
import 'package:finance_planner/core/errors/result.dart';
import 'package:finance_planner/core/search/amount_query.dart';
import 'package:finance_planner/features/documents/data/file_store.dart';
import 'package:finance_planner/features/documents/domain/document_models.dart';
import 'package:finance_planner/features/transactions/data/transaction_repository.dart'
    show escapeLike;

/// Resolves the file store on demand (it needs the app directory, which is
/// only known asynchronously on a device).
typedef FileStoreLoader = Future<FileStore> Function();

class DocumentRepository {
  DocumentRepository(this._db, this._loadStore);

  final AppDatabase _db;
  final FileStoreLoader _loadStore;

  static const String _selectDocument =
      'SELECT d.id, d.kind, d.merchant, d.document_number, d.document_date, '
      'd.currency_code, d.subtotal_minor, d.tax_minor, d.total_minor, '
      'd.ocr_status, d.ocr_confidence, d.content_hash, d.notes, d.created_at, '
      '(SELECT COUNT(*) FROM document_pages p '
      '  WHERE p.document_id = d.id AND p.deleted_at IS NULL) AS page_count, '
      '(SELECT COUNT(*) FROM transaction_documents td '
      '  JOIN transactions t ON t.id = td.transaction_id '
      '  WHERE td.document_id = d.id AND td.deleted_at IS NULL '
      '  AND t.deleted_at IS NULL) AS linked_count '
      'FROM documents d ';

  Set<ResultSetImplementation<dynamic, dynamic>> get _readsFrom => {
    _db.documents,
    _db.documentPages,
    _db.transactionDocuments,
    _db.transactions,
  };

  // --------------------------------------------------------------------
  // Reading
  // --------------------------------------------------------------------

  Stream<List<LedgerDocument>> watch(DocumentFilter filter) {
    final where = StringBuffer('WHERE d.deleted_at IS NULL');
    final vars = <Variable<Object>>[];

    final text = filter.query.trim();
    if (text.isNotEmpty) {
      final amount = AmountQuery.parse(text);
      final pattern = '%${escapeLike(text)}%';
      const textClause =
          "(d.merchant LIKE ? ESCAPE '\\' "
          " OR d.document_number LIKE ? ESCAPE '\\' "
          " OR d.notes LIKE ? ESCAPE '\\')";
      void addText() => vars.addAll([
        Variable.withString(pattern),
        Variable.withString(pattern),
        Variable.withString(pattern),
      ]);
      if (amount == null) {
        where.write(' AND $textClause');
        addText();
      } else {
        final total = amount.condition('d.total_minor');
        where.write(' AND (${total.sql}');
        vars.addAll(total.args.map(Variable.withInt));
        if (amount.alsoMatchesText) {
          where.write(' OR $textClause');
          addText();
        }
        where.write(')');
      }
    }
    if (filter.kind != null) {
      where.write(' AND d.kind = ?');
      vars.add(Variable.withString(filter.kind!.name));
    }
    if (filter.from != null) {
      where.write(' AND d.document_date >= ?');
      vars.add(Variable.withString(formatIsoDate(filter.from!)));
    }
    if (filter.to != null) {
      where.write(' AND d.document_date <= ?');
      vars.add(Variable.withString(formatIsoDate(filter.to!)));
    }
    if (filter.unlinkedOnly) {
      where.write(
        ' AND NOT EXISTS (SELECT 1 FROM transaction_documents td '
        'JOIN transactions t ON t.id = td.transaction_id '
        'WHERE td.document_id = d.id AND td.deleted_at IS NULL '
        'AND t.deleted_at IS NULL)',
      );
    }
    vars.add(Variable.withInt(filter.limit));

    return _db
        .customSelect(
          '$_selectDocument$where '
          'ORDER BY (d.document_date IS NULL), d.document_date DESC, '
          'd.created_at DESC LIMIT ?',
          variables: vars,
          readsFrom: _readsFrom,
        )
        .watch()
        .map((rows) => rows.map(_documentFromRow).toList());
  }

  Future<LedgerDocument?> _find(String id) async {
    final rows = await _db
        .customSelect(
          '${_selectDocument}WHERE d.id = ? AND d.deleted_at IS NULL',
          variables: [Variable.withString(id)],
          readsFrom: _readsFrom,
        )
        .get();
    return rows.isEmpty ? null : _documentFromRow(rows.first);
  }

  Future<DocumentDetail?> get(String id) async {
    final document = await _find(id);
    if (document == null) return null;

    final pageRows = await _db
        .customSelect(
          'SELECT p.id, p.page_no, p.file_id, f.relative_path, f.mime_type, '
          'p.thumbnail_file_id, tf.relative_path AS thumb_path, '
          'p.original_file_id, orig.relative_path AS original_path '
          'FROM document_pages p '
          'JOIN app_files f ON f.id = p.file_id '
          'LEFT JOIN app_files tf ON tf.id = p.thumbnail_file_id '
          'LEFT JOIN app_files orig ON orig.id = p.original_file_id '
          'WHERE p.document_id = ? AND p.deleted_at IS NULL '
          'ORDER BY p.page_no',
          variables: [Variable.withString(id)],
        )
        .get();

    final linkRows = await _db
        .customSelect(
          'SELECT t.id, t.title, t.occurred_on, t.amount_minor, t.currency_code '
          'FROM transaction_documents td '
          'JOIN transactions t ON t.id = td.transaction_id '
          'WHERE td.document_id = ? AND td.deleted_at IS NULL '
          'AND t.deleted_at IS NULL '
          'ORDER BY t.occurred_on DESC',
          variables: [Variable.withString(id)],
        )
        .get();

    return DocumentDetail(
      document: document,
      pages: [
        for (final r in pageRows)
          DocumentPageInfo(
            id: r.read<String>('id'),
            pageNo: r.read<int>('page_no'),
            fileId: r.read<String>('file_id'),
            relativePath: r.read<String>('relative_path'),
            mimeType: r.read<String>('mime_type'),
            thumbnailFileId: r.readNullable<String>('thumbnail_file_id'),
            thumbnailPath: r.readNullable<String>('thumb_path'),
            originalFileId: r.readNullable<String>('original_file_id'),
            originalPath: r.readNullable<String>('original_path'),
          ),
      ],
      linkedTransactions: [
        for (final r in linkRows)
          LinkedTransaction(
            id: r.read<String>('id'),
            title: r.read<String>('title'),
            occurredOn: r.read<String>('occurred_on'),
            amountMinor: r.read<int>('amount_minor'),
            currencyCode: r.read<String>('currency_code'),
          ),
      ],
    );
  }

  /// Emits the detail again whenever anything it depends on changes.
  Stream<DocumentDetail?> watchDetail(String id) {
    return _db
        .customSelect(
          'SELECT d.id FROM documents d WHERE d.id = ?',
          variables: [Variable.withString(id)],
          readsFrom: _readsFrom,
        )
        .watch()
        .asyncMap((_) => get(id));
  }

  // --------------------------------------------------------------------
  // Creating
  // --------------------------------------------------------------------

  /// Saves a document with its pages, optionally attached to a transaction.
  ///
  /// [pages] are the files shown for each page, in reading order, and must
  /// not be empty. When a page was cropped or rotated, [originals] holds the
  /// untouched original at the same index (null where the page is its own
  /// original). The content hash is computed from the originals.
  ///
  /// Order: files are already staged and hashed; one database transaction
  /// writes every row; only then are the files moved into place. If anything
  /// fails, the rows and files are removed again, so a failure leaves nothing
  /// half-saved.
  Future<Result<LedgerDocument>> create(
    DocumentInput input,
    List<StagedFile> pages, {
    List<StagedFile?>? originals,
    String? transactionId,
    bool discardOnFailure = true,
  }) async {
    final store = await _loadStore();
    // Several pages may share one original (the pages of an imported PDF),
    // so each file is listed, stored and moved once.
    final everyFile = <StagedFile>[
      for (final f in {
        ...pages,
        ...?originals?.whereType<StagedFile>(),
      }.toList())
        f,
    ];
    // With [discardOnFailure] false the staged files survive a rejected save,
    // so the caller can correct the input and try again.
    Future<Result<LedgerDocument>> fail(Failure failure) async {
      if (discardOnFailure) {
        for (final file in everyFile) {
          await store.discard(file);
        }
      }
      return Result.err(failure);
    }

    final invalid = _validate(input);
    if (invalid != null) return fail(invalid);
    if (pages.isEmpty) {
      return fail(
        const ValidationFailure('A document needs at least one page'),
      );
    }
    if (originals != null && originals.length != pages.length) {
      return fail(const ValidationFailure('Originals must match the pages'));
    }
    if (transactionId != null && !await _transactionExists(transactionId)) {
      return fail(const NotFoundFailure('That transaction no longer exists'));
    }

    final id = newId();
    final pageIds = <String>[for (final _ in pages) newId()];
    try {
      await _db.transaction(() async {
        await _db
            .into(_db.documents)
            .insert(
              _insertCompanion(
                id,
                input,
                contentHashForPages(pages, originals),
              ),
            );
        final registered = <String>{};
        for (var i = 0; i < pages.length; i++) {
          final original = originals?[i];
          // The original first: the page row refers to it.
          for (final f in [?original, pages[i]]) {
            if (!registered.add(f.id)) continue;
            await _db
                .into(_db.appFiles)
                .insert(
                  AppFilesCompanion.insert(
                    id: Value(f.id),
                    relativePath: f.relativePath,
                    mimeType: f.mimeType,
                    sizeBytes: f.sizeBytes,
                    sha256: f.sha256,
                    role: f.role,
                  ),
                );
          }
          await _db
              .into(_db.documentPages)
              .insert(
                DocumentPagesCompanion.insert(
                  id: Value(pageIds[i]),
                  documentId: id,
                  pageNo: i + 1,
                  fileId: pages[i].id,
                  originalFileId: Value(original?.id),
                ),
              );
        }
        if (transactionId != null) {
          await _db
              .into(_db.transactionDocuments)
              .insert(
                TransactionDocumentsCompanion.insert(
                  transactionId: transactionId,
                  documentId: id,
                ),
              );
        }
      });
    } on Object {
      return fail(const StorageFailure('The document could not be saved'));
    }

    final committed = <StagedFile>[];
    try {
      for (final file in everyFile) {
        await store.commit(file);
        committed.add(file);
      }
    } on Object {
      // Undo: remove the rows (created a moment ago, never synced) and files.
      await _hardDelete(id, everyFile);
      for (final file in committed) {
        await store.deleteCommitted(file.relativePath);
      }
      for (final file in everyFile) {
        await store.discard(file);
      }
      return const Result.err(
        StorageFailure('The document files could not be stored'),
      );
    }

    return Result.ok((await _find(id))!);
  }

  Future<void> _hardDelete(String documentId, List<StagedFile> files) {
    return _db.transaction(() async {
      await (_db.delete(
        _db.transactionDocuments,
      )..where((t) => t.documentId.equals(documentId))).go();
      await (_db.delete(
        _db.documentPages,
      )..where((t) => t.documentId.equals(documentId))).go();
      await (_db.delete(
        _db.documents,
      )..where((t) => t.id.equals(documentId))).go();
      for (final f in files) {
        await (_db.delete(_db.appFiles)..where((t) => t.id.equals(f.id))).go();
      }
    });
  }

  DocumentsCompanion _insertCompanion(
    String id,
    DocumentInput input,
    String contentHash,
  ) {
    return DocumentsCompanion.insert(
      id: Value(id),
      kind: input.kind.name,
      merchant: Value(_clean(input.merchant)),
      documentNumber: Value(_clean(input.documentNumber)),
      documentDate: Value(
        input.documentDate == null ? null : formatIsoDate(input.documentDate!),
      ),
      currencyCode: Value(input.currencyCode),
      subtotalMinor: Value(input.subtotalMinor),
      taxMinor: Value(input.taxMinor),
      totalMinor: Value(input.totalMinor),
      ocrStatus: Value(input.ocrStatus.name),
      ocrConfidence: Value(input.ocrConfidence),
      contentHash: Value(contentHash),
      notes: Value(_clean(input.notes)),
    );
  }

  // --------------------------------------------------------------------
  // Editing and deleting
  // --------------------------------------------------------------------

  Future<Result<LedgerDocument>> update(String id, DocumentInput input) async {
    final invalid = _validate(input);
    if (invalid != null) return Result.err(invalid);
    final existing = await (_db.select(
      _db.documents,
    )..where((t) => t.id.equals(id) & t.deletedAt.isNull())).getSingleOrNull();
    if (existing == null) {
      return const Result.err(
        NotFoundFailure('That document no longer exists'),
      );
    }
    await (_db.update(_db.documents)..where((t) => t.id.equals(id))).write(
      DocumentsCompanion(
        kind: Value(input.kind.name),
        merchant: Value(_clean(input.merchant)),
        documentNumber: Value(_clean(input.documentNumber)),
        documentDate: Value(
          input.documentDate == null
              ? null
              : formatIsoDate(input.documentDate!),
        ),
        currencyCode: Value(input.currencyCode),
        subtotalMinor: Value(input.subtotalMinor),
        taxMinor: Value(input.taxMinor),
        totalMinor: Value(input.totalMinor),
        ocrStatus: Value(input.ocrStatus.name),
        ocrConfidence: Value(input.ocrConfidence),
        notes: Value(_clean(input.notes)),
        updatedAt: Value(nowUtcMillis()),
        rev: Value(existing.rev + 1),
      ),
    );
    return Result.ok((await _find(id))!);
  }

  /// Soft-deletes a document with its pages and links. The transactions it
  /// was attached to are never touched, and the files stay on disk so
  /// [restore] can bring everything back.
  Future<Result<void>> delete(String id) async {
    final existing = await _find(id);
    if (existing == null) {
      return const Result.err(
        NotFoundFailure('That document no longer exists'),
      );
    }
    final now = nowUtcMillis();
    await _db.transaction(() async {
      for (final table in const ['document_pages', 'transaction_documents']) {
        await _db.customUpdate(
          'UPDATE $table SET deleted_at = ?, updated_at = ?, rev = rev + 1 '
          'WHERE document_id = ? AND deleted_at IS NULL',
          variables: [
            Variable.withInt(now),
            Variable.withInt(now),
            Variable.withString(id),
          ],
          updates: {_db.documentPages, _db.transactionDocuments},
        );
      }
      await _db.customUpdate(
        'UPDATE documents SET deleted_at = ?, updated_at = ?, rev = rev + 1 '
        'WHERE id = ?',
        variables: [
          Variable.withInt(now),
          Variable.withInt(now),
          Variable.withString(id),
        ],
        updates: {_db.documents},
      );
    });
    return const Result.ok(null);
  }

  /// Undoes [delete]: restores the document and exactly the pages and links
  /// that were removed with it.
  Future<Result<LedgerDocument>> restore(String id) async {
    final row =
        await (_db.select(_db.documents)
              ..where((t) => t.id.equals(id) & t.deletedAt.isNotNull()))
            .getSingleOrNull();
    if (row == null) {
      return const Result.err(NotFoundFailure('That document is not deleted'));
    }
    final stamp = row.deletedAt!;
    final now = nowUtcMillis();
    await _db.transaction(() async {
      for (final table in const ['document_pages', 'transaction_documents']) {
        await _db.customUpdate(
          'UPDATE $table SET deleted_at = NULL, updated_at = ?, '
          'rev = rev + 1 WHERE document_id = ? AND deleted_at = ?',
          variables: [
            Variable.withInt(now),
            Variable.withString(id),
            Variable.withInt(stamp),
          ],
          updates: {_db.documentPages, _db.transactionDocuments},
        );
      }
      await _db.customUpdate(
        'UPDATE documents SET deleted_at = NULL, updated_at = ?, '
        'rev = rev + 1 WHERE id = ?',
        variables: [Variable.withInt(now), Variable.withString(id)],
        updates: {_db.documents},
      );
    });
    return Result.ok((await _find(id))!);
  }

  // --------------------------------------------------------------------
  // Links
  // --------------------------------------------------------------------

  /// Attaches a document to a transaction. Attaching twice is a no-op.
  Future<Result<void>> linkTransaction(
    String documentId,
    String transactionId,
  ) async {
    if (await _find(documentId) == null) {
      return const Result.err(
        NotFoundFailure('That document no longer exists'),
      );
    }
    if (!await _transactionExists(transactionId)) {
      return const Result.err(
        NotFoundFailure('That transaction no longer exists'),
      );
    }
    final existing =
        await (_db.select(_db.transactionDocuments)..where(
              (t) =>
                  t.documentId.equals(documentId) &
                  t.transactionId.equals(transactionId) &
                  t.deletedAt.isNull(),
            ))
            .getSingleOrNull();
    if (existing != null) return const Result.ok(null);
    await _db
        .into(_db.transactionDocuments)
        .insert(
          TransactionDocumentsCompanion.insert(
            transactionId: transactionId,
            documentId: documentId,
          ),
        );
    return const Result.ok(null);
  }

  /// Detaches a document from a transaction. Neither is deleted.
  Future<void> unlinkTransaction(String documentId, String transactionId) {
    final now = nowUtcMillis();
    return _db.customUpdate(
      'UPDATE transaction_documents SET deleted_at = ?, updated_at = ?, '
      'rev = rev + 1 WHERE document_id = ? AND transaction_id = ? '
      'AND deleted_at IS NULL',
      variables: [
        Variable.withInt(now),
        Variable.withInt(now),
        Variable.withString(documentId),
        Variable.withString(transactionId),
      ],
      updates: {_db.transactionDocuments},
    );
  }

  /// Documents attached to a commitment, newest document date first.
  Stream<List<LedgerDocument>> watchForCommitment(String commitmentId) {
    return _db
        .customSelect(
          '${_selectDocument}WHERE d.deleted_at IS NULL AND EXISTS ('
          'SELECT 1 FROM commitment_documents cd '
          'WHERE cd.document_id = d.id AND cd.commitment_id = ? '
          'AND cd.deleted_at IS NULL) '
          'ORDER BY (d.document_date IS NULL), d.document_date DESC, '
          'd.created_at DESC',
          variables: [Variable.withString(commitmentId)],
          readsFrom: {..._readsFrom, _db.commitmentDocuments},
        )
        .watch()
        .map((rows) => rows.map(_documentFromRow).toList());
  }

  /// Attaches a document to a commitment (for example a contract or a bill).
  /// Attaching twice is a no-op.
  Future<Result<void>> linkCommitment(
    String documentId,
    String commitmentId,
  ) async {
    if (await _find(documentId) == null) {
      return const Result.err(
        NotFoundFailure('That document no longer exists'),
      );
    }
    final commitment =
        await (_db.select(_db.commitments)
              ..where((c) => c.id.equals(commitmentId) & c.deletedAt.isNull()))
            .getSingleOrNull();
    if (commitment == null) {
      return const Result.err(
        NotFoundFailure('That commitment no longer exists'),
      );
    }
    final existing =
        await (_db.select(_db.commitmentDocuments)..where(
              (t) =>
                  t.documentId.equals(documentId) &
                  t.commitmentId.equals(commitmentId) &
                  t.deletedAt.isNull(),
            ))
            .getSingleOrNull();
    if (existing != null) return const Result.ok(null);
    await _db
        .into(_db.commitmentDocuments)
        .insert(
          CommitmentDocumentsCompanion.insert(
            commitmentId: commitmentId,
            documentId: documentId,
          ),
        );
    return const Result.ok(null);
  }

  /// Detaches a document from a commitment. Neither is deleted.
  Future<void> unlinkCommitment(String documentId, String commitmentId) {
    final now = nowUtcMillis();
    return _db.customUpdate(
      'UPDATE commitment_documents SET deleted_at = ?, updated_at = ?, '
      'rev = rev + 1 WHERE document_id = ? AND commitment_id = ? '
      'AND deleted_at IS NULL',
      variables: [
        Variable.withInt(now),
        Variable.withInt(now),
        Variable.withString(documentId),
        Variable.withString(commitmentId),
      ],
      updates: {_db.commitmentDocuments},
    );
  }

  Future<bool> _transactionExists(String id) async {
    final row = await (_db.select(
      _db.transactions,
    )..where((t) => t.id.equals(id) & t.deletedAt.isNull())).getSingleOrNull();
    return row != null;
  }

  // --------------------------------------------------------------------
  // Duplicates
  // --------------------------------------------------------------------

  /// Documents that look like [query]. The caller decides what to do: the
  /// app asks the user and never blocks a save.
  ///
  /// Strongest reason first per document: same file, then same document
  /// number from the same merchant, then same merchant, date and total.
  Future<List<DuplicateMatch>> findDuplicates(DuplicateQuery query) async {
    final found = <String, DuplicateMatch>{};

    Future<void> collect(
      DuplicateReason reason,
      String condition,
      List<Variable<Object>> vars,
    ) async {
      final exclude = query.excludeId;
      final rows = await _db
          .customSelect(
            '$_selectDocument'
            'WHERE d.deleted_at IS NULL AND $condition'
            '${exclude == null ? '' : ' AND d.id <> ?'} '
            'ORDER BY d.created_at DESC',
            variables: [
              ...vars,
              if (exclude != null) Variable.withString(exclude),
            ],
            readsFrom: _readsFrom,
          )
          .get();
      for (final row in rows) {
        final doc = _documentFromRow(row);
        found.putIfAbsent(doc.id, () => DuplicateMatch(doc, reason));
      }
    }

    final hash = query.contentHash;
    if (hash != null && hash.isNotEmpty) {
      await collect(DuplicateReason.sameFile, 'd.content_hash = ?', [
        Variable.withString(hash),
      ]);
    }

    final merchant = _clean(query.merchant)?.toLowerCase();
    final number = _clean(query.documentNumber)?.toLowerCase();
    if (merchant != null && number != null) {
      await collect(
        DuplicateReason.sameNumber,
        'LOWER(TRIM(d.merchant)) = ? AND LOWER(TRIM(d.document_number)) = ?',
        [Variable.withString(merchant), Variable.withString(number)],
      );
    }
    if (merchant != null &&
        query.documentDate != null &&
        query.totalMinor != null) {
      await collect(
        DuplicateReason.sameDetails,
        'LOWER(TRIM(d.merchant)) = ? AND d.document_date = ? '
        'AND d.total_minor = ?',
        [
          Variable.withString(merchant),
          Variable.withString(formatIsoDate(query.documentDate!)),
          Variable.withInt(query.totalMinor!),
        ],
      );
    }
    return found.values.toList();
  }

  // --------------------------------------------------------------------
  // Files
  // --------------------------------------------------------------------

  /// Removes stale staging files and unreferenced files, and reports records
  /// whose file is missing. Safe to run at every start.
  Future<ReconcileReport> reconcileFiles({
    Duration grace = const Duration(hours: 1),
  }) async {
    final store = await _loadStore();
    final rows =
        await (_db.selectOnly(_db.appFiles)
              ..addColumns([_db.appFiles.relativePath])
              ..where(_db.appFiles.deletedAt.isNull()))
            .get();
    final registered = {
      for (final r in rows) r.read(_db.appFiles.relativePath)!,
    };
    return store.reconcile(registered, grace: grace);
  }

  /// Files that records refer to but that are not on disk. Read-only: it
  /// changes nothing, so it is safe to run whenever the user asks.
  Future<List<MissingFile>> findMissingFiles() async {
    final store = await _loadStore();
    const base =
        'SELECT d.id AS document_id, d.kind, d.merchant, p.page_no, '
        'f.relative_path, ';
    const from =
        'FROM document_pages p '
        'JOIN documents d ON d.id = p.document_id ';
    const live = 'WHERE p.deleted_at IS NULL AND d.deleted_at IS NULL';
    final rows = await _db
        .customSelect(
          '${base}0 AS part $from'
          'JOIN app_files f ON f.id = p.file_id $live '
          'UNION ALL '
          '${base}1 AS part $from'
          'JOIN app_files f ON f.id = p.thumbnail_file_id $live '
          'UNION ALL '
          '${base}2 AS part $from'
          'JOIN app_files f ON f.id = p.original_file_id $live '
          'ORDER BY 3, 1, 4, 6',
        )
        .get();
    final missing = <MissingFile>[];
    for (final row in rows) {
      final path = row.read<String>('relative_path');
      var exists = false;
      try {
        exists = store.resolve(path).existsSync();
      } on ArgumentError {
        // An unsafe stored path is never followed; the record is reported.
      }
      if (exists) continue;
      missing.add(
        MissingFile(
          documentId: row.read<String>('document_id'),
          kind: DocumentKind.fromName(row.read<String>('kind')),
          merchant: row.readNullable<String>('merchant'),
          pageNo: row.read<int>('page_no'),
          part: MissingPart.values[row.read<int>('part')],
        ),
      );
    }
    return missing;
  }

  // --------------------------------------------------------------------
  // Helpers
  // --------------------------------------------------------------------

  static String? _clean(String? text) {
    final trimmed = text?.trim();
    return trimmed == null || trimmed.isEmpty ? null : trimmed;
  }

  static Failure? _validate(DocumentInput input) {
    for (final value in [
      input.subtotalMinor,
      input.taxMinor,
      input.totalMinor,
    ]) {
      if (value != null && value < 0) {
        return const ValidationFailure('Amounts cannot be negative');
      }
    }
    final confidence = input.ocrConfidence;
    if (confidence != null && (confidence < 0 || confidence > 100)) {
      return const ValidationFailure('OCR confidence must be 0 to 100');
    }
    if ((input.merchant?.trim().length ?? 0) > 120) {
      return const ValidationFailure('The merchant name is too long');
    }
    if (!RegExp(r'^[A-Z]{3}$').hasMatch(input.currencyCode)) {
      return const ValidationFailure('Invalid currency');
    }
    return null;
  }

  static LedgerDocument _documentFromRow(QueryRow r) => LedgerDocument(
    id: r.read<String>('id'),
    kind: DocumentKind.fromName(r.read<String>('kind')),
    merchant: r.readNullable<String>('merchant'),
    documentNumber: r.readNullable<String>('document_number'),
    documentDate: r.readNullable<String>('document_date'),
    currencyCode: r.read<String>('currency_code'),
    subtotalMinor: r.readNullable<int>('subtotal_minor'),
    taxMinor: r.readNullable<int>('tax_minor'),
    totalMinor: r.readNullable<int>('total_minor'),
    ocrStatus: OcrStatus.fromName(r.read<String>('ocr_status')),
    ocrConfidence: r.readNullable<int>('ocr_confidence'),
    contentHash: r.readNullable<String>('content_hash'),
    notes: r.readNullable<String>('notes'),
    pageCount: r.read<int>('page_count'),
    linkedTransactionCount: r.read<int>('linked_count'),
    createdAt: r.read<int>('created_at'),
  );
}
