import 'package:material_ui/material_ui.dart';

/// What a message is about, which sets its icon.
enum MessageKind { info, success, error }

/// Shows a short message floating above the navigation bar, replacing any
/// message already showing. The look (rounded, floating) comes from the app
/// theme.
void showMessage(
  BuildContext context,
  String text, {
  MessageKind kind = MessageKind.info,
  String? actionLabel,
  VoidCallback? onAction,
}) {
  final scheme = Theme.of(context).colorScheme;
  final (icon, color) = switch (kind) {
    MessageKind.info => (Icons.info_outline, scheme.onInverseSurface),
    MessageKind.success => (Icons.check_circle_outline, scheme.inversePrimary),
    MessageKind.error => (Icons.error_outline, scheme.errorContainer),
  };
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        // A message with an action stays on screen unless told otherwise.
        persist: false,
        content: Row(
          children: [
            Icon(icon, size: 20, color: color),
            const SizedBox(width: 12),
            Expanded(child: Text(text)),
          ],
        ),
        action: actionLabel == null
            ? null
            : SnackBarAction(label: actionLabel, onPressed: onAction ?? () {}),
      ),
    );
}

/// Asks the user to confirm a destructive action.
Future<bool> confirmAction(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
}) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  return confirmed ?? false;
}
