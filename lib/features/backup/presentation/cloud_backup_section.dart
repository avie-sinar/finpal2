import 'dart:async';

import 'package:finance_planner/core/widgets/app_card.dart';
import 'package:finance_planner/core/widgets/feedback.dart';
import 'package:finance_planner/features/account/data/account_controller.dart';
import 'package:finance_planner/features/backup/data/drive_sync_controller.dart';
import 'package:finance_planner/features/backup/domain/backup_models.dart';
import 'package:finance_planner/features/backup/domain/drive_models.dart';
import 'package:finance_planner/features/backup/domain/drive_sync_state.dart';
import 'package:finance_planner/features/backup/presentation/backup_password_dialog.dart';
import 'package:finance_planner/features/backup/presentation/backup_screen.dart'
    show formatBackupSize, formatBackupTime;
import 'package:finance_planner/features/backup/presentation/restart_to_finish_dialog.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// The warning shown before a restore, word for word.
const String restoreWarning =
    'Restoring this backup will replace your current local financial data. '
    'Make sure you have backed up your current data before proceeding.';

String driveBackupStatusLabel(DriveBackupStatus status) => switch (status) {
  DriveBackupStatus.neverBackedUp => 'Never backed up',
  DriveBackupStatus.inProgress => 'In progress',
  DriveBackupStatus.successful => 'Successful',
  DriveBackupStatus.failed => 'Failed',
  DriveBackupStatus.requiresAttention => 'Requires attention',
};

String _restoreProgressLabel(DriveRestoreStatus status) => switch (status) {
  DriveRestoreStatus.loadingBackups => 'Loading backups…',
  DriveRestoreStatus.downloading => 'Downloading the backup…',
  DriveRestoreStatus.validating => 'Checking the backup…',
  DriveRestoreStatus.restoring => 'Restoring your data…',
  DriveRestoreStatus.idle ||
  DriveRestoreStatus.successful ||
  DriveRestoreStatus.failed => '',
};

/// The backup and restore part of More > Google Drive Sync. It is shown for a
/// signed-in account and says nothing about the account itself: whether data
/// is backed up is a separate matter.
class CloudBackupSection extends ConsumerStatefulWidget {
  const CloudBackupSection({super.key});

  @override
  ConsumerState<CloudBackupSection> createState() => _CloudBackupSectionState();
}

class _CloudBackupSectionState extends ConsumerState<CloudBackupSection> {
  @override
  void initState() {
    super.initState();
    // Reading the history is not allowed while the tree is being built.
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(ref.read(driveSyncProvider.notifier).refresh());
    });
  }

  DriveSyncController get _controller => ref.read(driveSyncProvider.notifier);

  Future<void> _backUp() async {
    await _controller.backUp();
    if (!mounted) return;
    final state = ref.read(driveSyncProvider);
    if (state.backup == DriveBackupStatus.successful) {
      showMessage(
        context,
        'Backup saved to Google Drive.',
        kind: MessageKind.success,
      );
    } else if (state.backupMessage != null) {
      showMessage(context, state.backupMessage!, kind: MessageKind.error);
    }
  }

  Future<void> _restore() async {
    final files = await _controller.loadBackups();
    if (!mounted) return;
    if (files == null) {
      final message = ref.read(driveSyncProvider).restoreMessage;
      if (message != null) showMessage(context, message);
      return;
    }
    if (files.isEmpty) {
      showMessage(context, 'There are no backups in Google Drive yet.');
      return;
    }
    final chosen = await showModalBottomSheet<DriveBackupFile>(
      useRootNavigator: true,
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => _BackupPicker(files: files),
    );
    if (chosen == null || !mounted) return;

    var prep = await _controller.prepareRestore(chosen);
    while (prep.kind == RestorePrepKind.needsPassword) {
      if (!mounted) return;
      if (prep.message != null) showMessage(context, prep.message!);
      final password = await showBackupPasswordDialog(context, confirm: false);
      if (password == null) {
        await _controller.cancelRestore();
        return;
      }
      prep = await _controller.providePassword(password);
    }
    if (!mounted) return;
    if (prep.kind == RestorePrepKind.failed) {
      showMessage(
        context,
        prep.message ?? 'The backup could not be read.',
        kind: MessageKind.error,
      );
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) =>
          _ConfirmRestoreDialog(file: chosen, summary: prep.summary!),
    );
    if (confirmed != true) {
      await _controller.cancelRestore();
      return;
    }
    await _controller.applyRestore();
    await _afterRestoreStep();
  }

  /// Shows what came of a restore or "go back" step. When the data is waiting
  /// for the app to be reopened, says so and offers to close the app.
  Future<void> _afterRestoreStep() async {
    if (!mounted) return;
    final message = ref.read(driveSyncProvider).restoreMessage;
    _controller.clearRestoreResult();
    if (message == restartNeededMessage) {
      await showRestartToFinishDialog(
        context,
        onCancel: _controller.cancelRestore,
      );
      return;
    }
    if (message != null) showMessage(context, message);
  }

  Future<void> _undo() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Go back?'),
        content: const Text(
          'Your data will be replaced with what it was before the last '
          'restore.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Go back'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await _controller.undoRestore();
    await _afterRestoreStep();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(driveSyncProvider);
    final canUseDrive = ref.watch(accountProvider.select((a) => a.canUseDrive));
    final textTheme = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final enabled = canUseDrive && !state.busy;
    final progress = state.backup == DriveBackupStatus.inProgress
        ? 'Backing up to Google Drive…'
        : _restoreProgressLabel(state.restore);
    final last = state.lastSuccess;
    final problem =
        state.backup == DriveBackupStatus.failed ||
        state.backup == DriveBackupStatus.requiresAttention;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text('Cloud backup', style: textTheme.titleMedium),
                  ),
                  Icon(
                    switch (state.backup) {
                      DriveBackupStatus.successful => Icons.check_circle,
                      DriveBackupStatus.inProgress => Icons.sync,
                      DriveBackupStatus.neverBackedUp => Icons.cloud_off,
                      DriveBackupStatus.failed ||
                      DriveBackupStatus.requiresAttention =>
                        Icons.warning_amber_rounded,
                    },
                    size: 16,
                    color: problem ? scheme.error : scheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    driveBackupStatusLabel(state.backup),
                    style: textTheme.labelMedium?.copyWith(
                      color: problem ? scheme.error : scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                last == null
                    ? 'No successful backup yet.'
                    : 'Last successful backup: '
                          '${formatBackupTime(last.atUtcMillis)} '
                          '(${formatBackupSize(last.sizeBytes)})',
              ),
              if (state.backupMessage != null && problem) ...[
                const SizedBox(height: 4),
                Text(
                  state.backupMessage!,
                  style: textTheme.bodySmall?.copyWith(color: scheme.error),
                ),
              ],
              if (progress.isNotEmpty) ...[
                const SizedBox(height: 12),
                Row(
                  children: [
                    const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    const SizedBox(width: 12),
                    Expanded(child: Text(progress)),
                  ],
                ),
              ],
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: enabled ? _backUp : null,
                icon: const Icon(Icons.cloud_upload_outlined),
                label: Text(
                  state.backup == DriveBackupStatus.failed
                      ? 'Try backup again'
                      : 'Back up now',
                ),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: enabled ? _restore : null,
                icon: const Icon(Icons.cloud_download_outlined),
                label: const Text('Restore from Google Drive'),
              ),
              const SizedBox(height: 8),
              Text(
                'Backups are only made and restored when you choose. They are '
                'kept in a hidden folder in your Google Drive that only this '
                'app can see. They are not password-locked.',
                style: textTheme.bodySmall,
              ),
            ],
          ),
        ),
        if (state.canUndo) ...[
          const SizedBox(height: 12),
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Last restore', style: textTheme.titleMedium),
                const SizedBox(height: 4),
                const Text(
                  'The data from before the last restore is still kept, so '
                  'you can go back to it.',
                ),
                const SizedBox(height: 8),
                OutlinedButton(
                  onPressed: enabled ? _undo : null,
                  child: const Text('Go back to the earlier data'),
                ),
              ],
            ),
          ),
        ],
        if (state.history.isNotEmpty) ...[
          const SizedBox(height: 12),
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Backup history', style: textTheme.titleMedium),
                const SizedBox(height: 8),
                for (final entry in state.history.take(8))
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      children: [
                        Icon(
                          entry.ok
                              ? Icons.check_circle_outline
                              : Icons.error_outline,
                          size: 18,
                          color: entry.ok ? scheme.primary : scheme.error,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(formatBackupTime(entry.atUtcMillis)),
                        ),
                        Text(
                          entry.ok
                              ? formatBackupSize(entry.sizeBytes)
                              : 'Failed',
                          style: textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _BackupPicker extends StatelessWidget {
  const _BackupPicker({required this.files});

  final List<DriveBackupFile> files;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.7,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(
                'Choose a backup',
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final file in files)
                    ListTile(
                      leading: const Icon(Icons.cloud_outlined),
                      title: Text(formatBackupTime(file.modifiedUtcMillis)),
                      subtitle: Text(_describe(file)),
                      onTap: () => Navigator.of(context).pop(file),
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

String _describe(DriveBackupFile file) {
  final parts = [
    file.name,
    formatBackupSize(file.sizeBytes),
    if (file.appVersion != null) 'App ${file.appVersion}',
    if (file.formatVersion != null) 'Format ${file.formatVersion}',
  ];
  return parts.join(' · ');
}

class _ConfirmRestoreDialog extends StatelessWidget {
  const _ConfirmRestoreDialog({required this.file, required this.summary});

  final DriveBackupFile file;
  final BackupSummary summary;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final version = summary.appVersion ?? file.appVersion;
    final format = file.formatVersion;
    return AlertDialog(
      title: const Text('Restore this backup?'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Made: ${formatBackupTime(summary.createdAtUtcMillis)}'),
            Text('File: ${file.name}'),
            Text('Size: ${formatBackupSize(file.sizeBytes)}'),
            if (version != null) Text('App version: $version'),
            if (format != null) Text('Backup format: $format'),
            const SizedBox(height: 12),
            const Text(restoreWarning),
            const SizedBox(height: 8),
            Text(
              'A copy of your current data is kept automatically, so you can '
              'go back if you change your mind.',
              style: textTheme.bodySmall,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('Confirm Restore'),
        ),
      ],
    );
  }
}
