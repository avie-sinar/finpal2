import 'package:finance_planner/features/documents/data/file_store.dart';
import 'package:finance_planner/features/documents/domain/document_models.dart';
import 'package:finance_planner/features/documents/domain/receipt_draft.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// A scan waiting to be reviewed and saved.
class ScanSession {
  const ScanSession({
    required this.pages,
    required this.draft,
    required this.check,
    required this.warnings,
    required this.ocrStatus,
    this.originals,
  });

  final List<StagedFile> pages;

  /// See `ScanResult.originals`.
  final List<StagedFile?>? originals;

  /// Every distinct staged file, for discarding.
  List<StagedFile> get allFiles => [
        ...{...pages, ...?originals?.whereType<StagedFile>()},
      ];
  final ReceiptDraft draft;
  final Set<DraftField> check;
  final List<String> warnings;
  final OcrStatus ocrStatus;
}

/// Hands a scan from the capture screen to the review screen (go_router
/// routes carry only strings, not staged files).
class ScanSessionNotifier extends Notifier<ScanSession?> {
  @override
  ScanSession? build() => null;

  void start(ScanSession session) => state = session;

  void clear() => state = null;
}

final scanSessionProvider = NotifierProvider<ScanSessionNotifier, ScanSession?>(
  ScanSessionNotifier.new,
);
