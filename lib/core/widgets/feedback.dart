import 'package:finance_planner/core/theme/appearance_settings.dart';
import 'package:material_ui/material_ui.dart';

/// What a message is about, which sets its icon.
enum MessageKind { info, success, error }

/// One short message with an optional action such as Undo.
class AppMessage {
  const AppMessage({
    required this.text,
    this.kind = MessageKind.info,
    this.actionLabel,
    this.onAction,
  });

  final String text;
  final MessageKind kind;
  final String? actionLabel;
  final VoidCallback? onAction;
}

/// Holds the message being shown. The app mounts one [MessageHost] that
/// listens to this, so every message appears in the same place whatever
/// screen (or floating button) is underneath.
class MessageCenter extends ChangeNotifier {
  MessageCenter._();

  static final MessageCenter instance = MessageCenter._();

  int _hosts = 0;
  AppMessage? _current;
  int _serial = 0;

  /// Whether a [MessageHost] is on screen. Without one (a bare test app,
  /// say) messages fall back to a plain SnackBar.
  bool get hasHost => _hosts > 0;
  AppMessage? get current => _current;

  /// Changes for every new message so the host restarts its timer even when
  /// the same text is shown twice.
  int get serial => _serial;

  void show(AppMessage message) {
    _current = message;
    _serial++;
    notifyListeners();
  }

  void dismiss() {
    if (_current == null) return;
    _current = null;
    notifyListeners();
  }

  void attachHost() => _hosts++;

  void detachHost() {
    _hosts--;
    if (_hosts <= 0) {
      _hosts = 0;
      _current = null;
    }
  }
}

/// Shows messages for a screen that may close before the message appears.
///
/// Take one with [MessageSender.of] while the screen is still open, close the
/// screen, then call [show].
class MessageSender {
  const MessageSender._(this._messenger, this._scheme);

  factory MessageSender.of(BuildContext context) => MessageSender._(
    ScaffoldMessenger.maybeOf(context),
    Theme.of(context).colorScheme,
  );

  final ScaffoldMessengerState? _messenger;
  final ColorScheme _scheme;

  void show(
    String text, {
    MessageKind kind = MessageKind.info,
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    final message = AppMessage(
      text: text,
      kind: kind,
      actionLabel: actionLabel,
      onAction: onAction,
    );
    final center = MessageCenter.instance;
    if (center.hasHost) {
      center.show(message);
      return;
    }
    final messenger = _messenger;
    if (messenger == null) return;
    final (icon, color) = _look(kind, _scheme);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          // A message with an action stays on screen unless told otherwise.
          persist: false,
          dismissDirection: DismissDirection.horizontal,
          content: Row(
            children: [
              Icon(icon, size: 20, color: color),
              const SizedBox(width: 12),
              Expanded(child: Text(text)),
            ],
          ),
          action: actionLabel == null
              ? null
              : SnackBarAction(
                  label: actionLabel,
                  onPressed: onAction ?? () {},
                ),
        ),
      );
  }
}

(IconData, Color) _look(MessageKind kind, ColorScheme scheme) => switch (kind) {
  MessageKind.info => (Icons.info_outline, scheme.onInverseSurface),
  MessageKind.success => (Icons.check_circle_outline, scheme.inversePrimary),
  MessageKind.error => (Icons.error_outline, scheme.errorContainer),
};

/// Shows a short message, replacing any message already showing. Where it
/// appears follows the Appearance setting.
void showMessage(
  BuildContext context,
  String text, {
  MessageKind kind = MessageKind.info,
  String? actionLabel,
  VoidCallback? onAction,
}) => MessageSender.of(
  context,
).show(text, kind: kind, actionLabel: actionLabel, onAction: onAction);

/// Draws the current [MessageCenter] message over [child], at the top or the
/// bottom. At the bottom it clears the navigation bar, so it sits in the same
/// spot on every screen.
class MessageHost extends StatefulWidget {
  const MessageHost({
    required this.child,
    required this.position,
    this.bottomClearance = 0,
    super.key,
  });

  final Widget child;
  final MessagePosition position;

  /// Space to keep free at the bottom (the navigation bar), on top of the
  /// system inset.
  final double bottomClearance;

  @override
  State<MessageHost> createState() => _MessageHostState();
}

class _MessageHostState extends State<MessageHost>
    with SingleTickerProviderStateMixin {
  static const _plain = Duration(seconds: 4);
  static const _withAction = Duration(seconds: 7);

  final MessageCenter _center = MessageCenter.instance;
  late final AnimationController _life = AnimationController(vsync: this)
    ..addStatusListener((status) {
      if (status == AnimationStatus.completed) _center.dismiss();
    });
  AppMessage? _shown;

  @override
  void initState() {
    super.initState();
    _center.attachHost();
    _center.addListener(_onChange);
  }

  @override
  void dispose() {
    _center.removeListener(_onChange);
    _center.detachHost();
    _life.dispose();
    super.dispose();
  }

  void _onChange() {
    final next = _center.current;
    if (next == null) {
      _life.stop();
      setState(() => _shown = null);
      return;
    }
    _life.duration = next.actionLabel == null ? _plain : _withAction;
    setState(() => _shown = next);
    _life.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    final message = _shown;
    final media = MediaQuery.of(context);
    final top = widget.position == MessagePosition.top;
    return Stack(
      children: [
        widget.child,
        if (message != null)
          Positioned(
            left: 16,
            right: 16,
            top: top ? media.padding.top + 8 : null,
            bottom: top
                ? null
                : media.padding.bottom + widget.bottomClearance + 12,
            child: _MessageCard(
              key: ValueKey(_center.serial),
              message: message,
              fromTop: top,
              onClose: _center.dismiss,
            ),
          ),
      ],
    );
  }
}

class _MessageCard extends StatelessWidget {
  const _MessageCard({
    required this.message,
    required this.fromTop,
    required this.onClose,
    super.key,
  });

  final AppMessage message;
  final bool fromTop;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (icon, color) = _look(message.kind, scheme);
    final label = message.actionLabel;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 180),
      builder: (context, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(
          offset: Offset(0, (fromTop ? -12 : 12) * (1 - t)),
          child: child,
        ),
      ),
      child: Dismissible(
        key: ValueKey(message),
        direction: DismissDirection.horizontal,
        onDismissed: (_) => onClose(),
        child: Material(
          color: scheme.inverseSurface,
          elevation: 6,
          shadowColor: scheme.shadow,
          borderRadius: BorderRadius.circular(16),
          child: Padding(
            padding: EdgeInsets.fromLTRB(16, 4, label == null ? 16 : 4, 4),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 44),
              child: Row(
                children: [
                  Icon(icon, size: 20, color: color),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      message.text,
                      style: TextStyle(color: scheme.onInverseSurface),
                    ),
                  ),
                  if (label != null)
                    TextButton(
                      style: TextButton.styleFrom(
                        foregroundColor: scheme.inversePrimary,
                      ),
                      onPressed: () {
                        onClose();
                        message.onAction?.call();
                      },
                      child: Text(label),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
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
