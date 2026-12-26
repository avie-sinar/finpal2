import 'package:finance_planner/app/router/app_router.dart';
import 'package:finance_planner/core/widgets/feedback.dart';
import 'package:finance_planner/features/documents/data/capture_service.dart';
import 'package:finance_planner/features/documents/data/scan_providers.dart';
import 'package:finance_planner/features/documents/data/scan_session.dart';
import 'package:finance_planner/features/foundation/data/profile_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// Entry point for adding a receipt: choose where the image comes from, read
/// it, then open the review screen.
class ScanReceiptScreen extends ConsumerStatefulWidget {
  const ScanReceiptScreen({super.key});

  @override
  ConsumerState<ScanReceiptScreen> createState() => _ScanReceiptScreenState();
}

class _ScanReceiptScreenState extends ConsumerState<ScanReceiptScreen> {
  bool _busy = false;

  Future<void> _run(CaptureSource source) async {
    setState(() => _busy = true);
    try {
      final files = await ref
          .read(receiptCaptureServiceProvider)
          .capture(source);
      if (files.isEmpty) return;
      final pipeline = await ref.read(scanPipelineProvider.future);
      final currency = await ref
          .read(profileRepositoryProvider)
          .defaultCurrency();
      final isPdf =
          files.length == 1 && files.single.path.toLowerCase().endsWith('.pdf');
      final result = isPdf
          ? await pipeline.processPdf(files.single, currencyCode: currency)
          : await pipeline.process(files, currencyCode: currency);
      if (!mounted) return;
      ref
          .read(scanSessionProvider.notifier)
          .start(
            ScanSession(
              pages: result.pages,
              draft: result.draft,
              check: result.check,
              warnings: result.warnings,
              ocrStatus: result.ocrStatus,
              originals: result.originals,
            ),
          );
      context.pushReplacement(AppRoutes.reviewReceipt);
    } on FormatException catch (e) {
      if (mounted) {
        showMessage(
          context,
          e.message.startsWith('More than')
              ? 'That PDF has too many pages (up to 10).'
              : 'That file type is not supported. Use a photo or a PDF.',
        );
      }
    } on Object {
      if (mounted) {
        showMessage(
          context,
          'The image could not be read. Please try again.',
          kind: MessageKind.error,
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Add receipt')),
      body: _busy
          ? const Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircularProgressIndicator(),
                  SizedBox(height: 16),
                  Text('Reading the receipt on this device...'),
                ],
              ),
            )
          : ListView(
              children: [
                ListTile(
                  leading: const Icon(Icons.document_scanner_outlined),
                  title: const Text('Scan'),
                  subtitle: const Text('Finds the edges and crops the page'),
                  onTap: () => _run(CaptureSource.scanner),
                ),
                ListTile(
                  leading: const Icon(Icons.photo_camera_outlined),
                  title: const Text('Take a photo'),
                  onTap: () => _run(CaptureSource.camera),
                ),
                ListTile(
                  leading: const Icon(Icons.photo_library_outlined),
                  title: const Text('Choose from gallery'),
                  subtitle: const Text('Pick several for a multi-page receipt'),
                  onTap: () => _run(CaptureSource.gallery),
                ),
                ListTile(
                  leading: const Icon(Icons.picture_as_pdf_outlined),
                  title: const Text('Import a PDF'),
                  subtitle: const Text('Up to 10 pages'),
                  onTap: () => _run(CaptureSource.pdf),
                ),
                const Padding(
                  padding: EdgeInsets.all(16),
                  child: Text(
                    'Text is read on your phone. Nothing is uploaded.',
                  ),
                ),
              ],
            ),
    );
  }
}
