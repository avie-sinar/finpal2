import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:finance_planner/core/dates/local_date.dart';
import 'package:finance_planner/core/errors/result.dart';
import 'package:finance_planner/core/widgets/feedback.dart';
import 'package:finance_planner/core/widgets/menu_group.dart';
import 'package:finance_planner/features/backup/data/backup_providers.dart';
import 'package:finance_planner/features/backup/data/restore_swap.dart';
import 'package:finance_planner/features/backup/domain/backup_models.dart';
import 'package:finance_planner/features/backup/presentation/backup_password_dialog.dart';
import 'package:finance_planner/features/backup/presentation/restart_to_finish_dialog.dart';
import 'package:finance_planner/features/documents/data/document_exporter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

String _two(int n) => n.toString().padLeft(2, '0');

/// `22 Dec 2026, 16:30`
String formatBackupTime(int utcMillis) {
  final t = DateTime.fromMillisecondsSinceEpoch(
    utcMillis,
    isUtc: true,
  ).toLocal();
  return '${formatShortDate(t)}, ${_two(t.hour)}:${_two(t.minute)}';
}

/// `2.4 MB`
String formatBackupSize(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
  if (bytes < 1024 * 1024 * 1024) {
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
  return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB';
}

Future<T> _withProgress<T>(
  BuildContext context,
  String label,
  Future<T> Function() work,
) async {
  unawaited(
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => PopScope(
        canPop: false,
        child: AlertDialog(
          content: Row(
            children: [
              const SizedBox(
                width: 28,
                height: 28,
                child: CircularProgressIndicator(strokeWidth: 3),
              ),
              const SizedBox(width: 20),
              Expanded(child: Text(label)),
            ],
          ),
        ),
      ),
    ),
  );
  try {
    return await work();
  } finally {
    if (context.mounted) Navigator.of(context, rootNavigator: true).pop();
  }
}

/// Settings > Backup & restore.
class BackupScreen extends ConsumerWidget {
  const BackupScreen({super.key});

  Future<void> _backUp(BuildContext context, WidgetRef ref) async {
    final password = await showBackupPasswordDialog(context, confirm: true);
    if (password == null || !context.mounted) return;
    final service = ref.read(backupServiceProvider);
    final result = await _withProgress(
      context,
      'Making your backup. This can take a minute.',
      () => service.createBackup(password),
    );
    ref.invalidate(backupStatusProvider);
    if (!context.mounted) return;
    switch (result) {
      case Err(:final failure):
        showMessage(context, failure.message, kind: MessageKind.error);
      case Ok(:final value):
        try {
          await ref.read(fileSharerProvider).shareFiles([
            File(value.path),
          ], subject: 'Finance Planner backup');
        } on Object {
          if (context.mounted) {
            showMessage(
              context,
              'The backup was made but could not be shared.',
            );
          }
        }
    }
  }

  Future<void> _restore(BuildContext context, WidgetRef ref) async {
    final picked = await FilePicker.pickFile();
    final path = picked?.path;
    if (path == null || !context.mounted) return;
    final password = await showBackupPasswordDialog(context, confirm: false);
    if (password == null || !context.mounted) return;
    final service = ref.read(backupServiceProvider);
    final result = await _withProgress(
      context,
      'Checking the backup. This can take a minute.',
      () => service.prepareRestore(File(path), password),
    );
    ref.invalidate(backupStatusProvider);
    if (!context.mounted) return;
    switch (result) {
      case Err(:final failure):
        showMessage(context, failure.message, kind: MessageKind.error);
      case Ok(:final value):
        await _confirmAndSchedule(context, ref, value);
    }
  }

  Future<void> _confirmAndSchedule(
    BuildContext context,
    WidgetRef ref,
    BackupSummary summary,
  ) async {
    final service = ref.read(backupServiceProvider);
    final confirmed = await confirmAction(
      context,
      title: 'Replace everything on this phone?',
      message:
          'This backup was made on ${formatBackupTime(summary.createdAtUtcMillis)} '
          'and holds ${summary.fileCount} stored '
          '${summary.fileCount == 1 ? 'file' : 'files'}.\n\n'
          'Everything now on this phone is replaced when you next open '
          'the app. The current data is kept, so you can go back.',
      confirmLabel: 'Restore',
    );
    if (!confirmed) {
      await service.cancelRestore();
      ref.invalidate(backupStatusProvider);
      return;
    }
    await service.scheduleRestore();
    ref.invalidate(backupStatusProvider);
    if (!context.mounted) return;
    await _restartDialog(context, ref);
  }

  Future<void> _restartDialog(BuildContext context, WidgetRef ref) =>
      showRestartToFinishDialog(
        context,
        onCancel: () async {
          await ref.read(backupServiceProvider).cancelRestore();
          ref.invalidate(backupStatusProvider);
        },
      );

  Future<void> _undo(BuildContext context, WidgetRef ref) async {
    final confirmed = await confirmAction(
      context,
      title: 'Go back to the earlier data?',
      message:
          'The data that was on this phone before the last restore comes '
          'back when you next open the app. What is on the phone now is '
          'kept, so you can switch again.',
      confirmLabel: 'Go back',
    );
    if (!confirmed || !context.mounted) return;
    final result = await ref.read(backupServiceProvider).scheduleUndo();
    ref.invalidate(backupStatusProvider);
    if (!context.mounted) return;
    if (result case Err(:final failure)) {
      showMessage(context, failure.message, kind: MessageKind.error);
      return;
    }
    await _restartDialog(context, ref);
  }

  Future<void> _cancelPending(BuildContext context, WidgetRef ref) async {
    await ref.read(backupServiceProvider).cancelRestore();
    ref.invalidate(backupStatusProvider);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(backupStatusProvider);
    final textTheme = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Backup & restore')),
      body: status.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, stack) =>
            const Center(child: Text('The backup status could not be read.')),
        data: (status) => ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: [
            if (status.restorePending) ...[
              SectionCard(
                icon: Icons.restart_alt,
                color: const Color(0xFFF59E0B),
                title: 'Restart the app to finish',
                subtitle:
                    'A restore is ready. Close the app completely and '
                    'open it again. Until then nothing has changed.',
                child: Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: () => _cancelPending(context, ref),
                    child: const Text('Cancel the restore'),
                  ),
                ),
              ),
              const SizedBox(height: 16),
            ],
            if (status.lastRestore case final restore?) ...[
              _RestoreNote(outcome: restore),
              const SizedBox(height: 16),
            ],
            SectionCard(
              icon: Icons.backup_outlined,
              color: const Color(0xFF3B82F6),
              title: 'Back up',
              subtitle: status.lastBackup == null
                  ? 'No backup has been made yet.'
                  : 'Last backup: ${formatBackupTime(status.lastBackup!.atUtcMillis)} '
                        '(${formatBackupSize(status.lastBackup!.sizeBytes)})',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Everything is saved in one file, locked with a password '
                    'you choose: your records and the stored receipts. Save '
                    'it to Drive, Files or send it to yourself. Nothing is '
                    'uploaded by the app.',
                    style: textTheme.bodySmall,
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: () => _backUp(context, ref),
                      icon: const Icon(Icons.backup_outlined),
                      label: const Text('Back up now'),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            SectionCard(
              icon: Icons.restore_outlined,
              color: const Color(0xFF22C55E),
              title: 'Restore',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Pick a backup file and enter its password. Everything on '
                    'this phone is replaced by what is in the backup.',
                    style: textTheme.bodySmall,
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: () => _restore(context, ref),
                      icon: const Icon(Icons.restore_outlined),
                      label: const Text('Restore from a file'),
                    ),
                  ),
                  if (status.hasSafetyCopy && !status.restorePending)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: TextButton.icon(
                        onPressed: () => _undo(context, ref),
                        icon: const Icon(Icons.undo),
                        label: const Text('Go back to the data from before'),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RestoreNote extends StatelessWidget {
  const _RestoreNote({required this.outcome});

  final RestoreOutcome outcome;

  @override
  Widget build(BuildContext context) {
    final when = formatBackupTime(outcome.atUtcMillis);
    final text = switch (outcome.status) {
      RestoreStatus.applied => 'Restored on $when.',
      RestoreStatus.rolledBack =>
        'The restore on $when did not finish, so your earlier data was put '
            'back. Nothing was lost. You can try again.',
      RestoreStatus.failed =>
        'The restore on $when could not be done. Your data was not changed.',
    };
    final failed = outcome.status != RestoreStatus.applied;
    return SectionCard(
      icon: failed ? Icons.error_outline : Icons.check_circle_outline,
      color: failed ? const Color(0xFFEF4444) : const Color(0xFF22C55E),
      title: 'Last restore',
      child: Text(text),
    );
  }
}
