import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:finance_planner/core/dates/local_date.dart';
import 'package:finance_planner/core/errors/result.dart';
import 'package:finance_planner/core/widgets/app_card.dart';
import 'package:finance_planner/core/widgets/feedback.dart';
import 'package:finance_planner/features/backup/data/backup_providers.dart';
import 'package:finance_planner/features/backup/data/drive_backup_service.dart'
    show driveBackupsKept;
import 'package:finance_planner/features/backup/data/restore_swap.dart';
import 'package:finance_planner/features/backup/domain/backup_models.dart';
import 'package:finance_planner/features/backup/domain/drive_models.dart';
import 'package:finance_planner/features/backup/presentation/backup_password_dialog.dart';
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
        showMessage(context, failure.message);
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
        showMessage(context, failure.message);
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
    if (confirmed) {
      await service.scheduleRestore();
    } else {
      await service.cancelRestore();
    }
    ref.invalidate(backupStatusProvider);
  }

  Future<void> _connectDrive(BuildContext context, WidgetRef ref) async {
    try {
      await ref.read(driveAccessProvider).signIn();
    } on DriveException catch (e) {
      if (context.mounted) showMessage(context, e.message);
    }
    ref.invalidate(driveAccountProvider);
  }

  Future<void> _disconnectDrive(BuildContext context, WidgetRef ref) async {
    final confirmed = await confirmAction(
      context,
      title: 'Disconnect Google Drive?',
      message:
          'Backups already in Google Drive stay there. You can connect '
          'again at any time.',
      confirmLabel: 'Disconnect',
    );
    if (!confirmed) return;
    await ref.read(driveAccessProvider).signOut();
    ref.invalidate(driveAccountProvider);
  }

  Future<void> _backUpToDrive(BuildContext context, WidgetRef ref) async {
    final password = await showBackupPasswordDialog(context, confirm: true);
    if (password == null || !context.mounted) return;
    final result = await _withProgress(
      context,
      'Making your backup and sending it to Google Drive.',
      () => ref.read(driveBackupServiceProvider).backUp(password),
    );
    ref.invalidate(backupStatusProvider);
    if (!context.mounted) return;
    showMessage(context, switch (result) {
      Err(:final failure) => failure.message,
      Ok() => 'Backed up to Google Drive.',
    });
  }

  Future<void> _restoreFromDrive(BuildContext context, WidgetRef ref) async {
    final service = ref.read(driveBackupServiceProvider);
    final listed = await _withProgress(
      context,
      'Looking in Google Drive.',
      service.list,
    );
    if (!context.mounted) return;
    final List<DriveBackupFile> files;
    switch (listed) {
      case Err(:final failure):
        showMessage(context, failure.message);
        return;
      case Ok(:final value):
        files = value;
    }
    if (files.isEmpty) {
      showMessage(context, 'There are no backups in Google Drive yet.');
      return;
    }
    final chosen = await showModalBottomSheet<DriveBackupFile>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            const ListTile(title: Text('Choose a backup')),
            for (final file in files)
              ListTile(
                leading: const Icon(Icons.cloud_outlined),
                title: Text(formatBackupTime(file.modifiedUtcMillis)),
                subtitle: Text(formatBackupSize(file.sizeBytes)),
                onTap: () => Navigator.of(sheetContext).pop(file),
              ),
          ],
        ),
      ),
    );
    if (chosen == null || !context.mounted) return;
    final password = await showBackupPasswordDialog(context, confirm: false);
    if (password == null || !context.mounted) return;
    final result = await _withProgress(
      context,
      'Downloading and checking the backup.',
      () => service.prepareRestore(chosen, password),
    );
    ref.invalidate(backupStatusProvider);
    if (!context.mounted) return;
    switch (result) {
      case Err(:final failure):
        showMessage(context, failure.message);
      case Ok(:final value):
        await _confirmAndSchedule(context, ref, value);
    }
  }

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
    if (result case Err(:final failure)) showMessage(context, failure.message);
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
          padding: const EdgeInsets.all(16),
          children: [
            if (status.restorePending) ...[
              AppCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Restart the app to finish',
                      style: textTheme.titleMedium,
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'A restore is ready. Close the app completely and open '
                      'it again. Until then nothing has changed.',
                    ),
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton(
                        onPressed: () => _cancelPending(context, ref),
                        child: const Text('Cancel the restore'),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
            ],
            if (status.lastRestore case final restore?) ...[
              _RestoreNote(outcome: restore),
              const SizedBox(height: 12),
            ],
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Back up', style: textTheme.titleMedium),
                  const SizedBox(height: 4),
                  Text(
                    status.lastBackup == null
                        ? 'No backup has been made yet.'
                        : 'Last backup: ${formatBackupTime(status.lastBackup!.atUtcMillis)} '
                              '(${formatBackupSize(status.lastBackup!.sizeBytes)})',
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Everything is saved in one file, locked with a password '
                    'you choose: your records and the stored receipts. Save '
                    'it to Drive, Files or send it to yourself. Nothing is '
                    'uploaded by the app.',
                    style: textTheme.bodySmall,
                  ),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: () => _backUp(context, ref),
                    icon: const Icon(Icons.backup_outlined),
                    label: const Text('Back up now'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Restore', style: textTheme.titleMedium),
                  const SizedBox(height: 4),
                  Text(
                    'Pick a backup file and enter its password. Everything on '
                    'this phone is replaced by what is in the backup.',
                    style: textTheme.bodySmall,
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: () => _restore(context, ref),
                    icon: const Icon(Icons.restore_outlined),
                    label: const Text('Restore from a file'),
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
            const SizedBox(height: 12),
            _DriveCard(
              status: status,
              onConnect: () => _connectDrive(context, ref),
              onDisconnect: () => _disconnectDrive(context, ref),
              onBackUp: () => _backUpToDrive(context, ref),
              onRestore: () => _restoreFromDrive(context, ref),
            ),
          ],
        ),
      ),
    );
  }
}

class _DriveCard extends ConsumerWidget {
  const _DriveCard({
    required this.status,
    required this.onConnect,
    required this.onDisconnect,
    required this.onBackUp,
    required this.onRestore,
  });

  final BackupStatus status;
  final VoidCallback onConnect;
  final VoidCallback onDisconnect;
  final VoidCallback onBackUp;
  final VoidCallback onRestore;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final textTheme = Theme.of(context).textTheme;
    final account = ref.watch(driveAccountProvider).value;
    final last = status.lastDriveBackup;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Google Drive', style: textTheme.titleMedium),
          const SizedBox(height: 4),
          Text(
            'Keep backups in a hidden folder in your Google Drive that only '
            'this app can see. The file is locked with your password before '
            'it leaves the phone, and the $driveBackupsKept most recent '
            'backups are kept.',
            style: textTheme.bodySmall,
          ),
          const SizedBox(height: 8),
          if (account == null)
            OutlinedButton.icon(
              onPressed: onConnect,
              icon: const Icon(Icons.login),
              label: const Text('Connect Google Drive'),
            )
          else ...[
            Text('Connected as $account'),
            if (last != null)
              Text(
                'Last Drive backup: ${formatBackupTime(last.atUtcMillis)}',
                style: textTheme.bodySmall,
              ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.icon(
                  onPressed: onBackUp,
                  icon: const Icon(Icons.cloud_upload_outlined),
                  label: const Text('Back up to Drive'),
                ),
                OutlinedButton.icon(
                  onPressed: onRestore,
                  icon: const Icon(Icons.cloud_download_outlined),
                  label: const Text('Restore from Drive'),
                ),
                TextButton(
                  onPressed: onDisconnect,
                  child: const Text('Disconnect'),
                ),
              ],
            ),
          ],
        ],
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
    return Text(text, style: Theme.of(context).textTheme.bodySmall);
  }
}
