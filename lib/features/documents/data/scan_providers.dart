import 'package:finance_planner/features/documents/data/document_providers.dart';
import 'package:finance_planner/features/documents/data/pdf_rasterizer.dart';
import 'package:finance_planner/features/documents/data/receipt_save_service.dart';
import 'package:finance_planner/features/documents/data/scan_pipeline.dart';
import 'package:finance_planner/features/documents/data/text_recognizer.dart';
import 'package:finance_planner/features/transactions/data/transaction_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final scanPipelineProvider = FutureProvider<ScanPipeline>((ref) async {
  final store = await ref.watch(fileStoreProvider.future);
  return ScanPipeline(
    store: store,
    recognizer: ref.watch(receiptTextRecognizerProvider),
    rasterizer: ref.watch(pdfRasterizerProvider),
  );
});

final receiptSaveServiceProvider = Provider<ReceiptSaveService>(
  (ref) => ReceiptSaveService(
    ref.watch(transactionRepositoryProvider),
    ref.watch(documentRepositoryProvider),
  ),
);
