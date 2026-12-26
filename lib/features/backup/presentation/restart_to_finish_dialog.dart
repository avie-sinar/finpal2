import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Tells the user a restore is ready and waits for the app to be reopened.
/// The user closes the app now, or cancels the restore ([onCancel] drops it
/// and the data stays exactly as it is).
Future<void> showRestartToFinishDialog(
  BuildContext context, {
  required Future<void> Function() onCancel,
}) => showDialog<void>(
  context: context,
  barrierDismissible: false,
  builder: (dialogContext) => PopScope(
    canPop: false,
    child: AlertDialog(
      title: const Text('Close the app to finish'),
      content: const Text(
        'Your data will be replaced when you open the app again. Nothing '
        'has changed yet.',
      ),
      actions: [
        TextButton(
          onPressed: () async {
            await onCancel();
            if (dialogContext.mounted) Navigator.of(dialogContext).pop();
          },
          child: const Text('Cancel the restore'),
        ),
        FilledButton(
          onPressed: SystemNavigator.pop,
          child: const Text('Close the app'),
        ),
      ],
    ),
  ),
);
