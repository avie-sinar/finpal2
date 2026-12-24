import 'package:material_ui/material_ui.dart';

/// Keeps the validation message for each field of a form, so it can be shown
/// right under that field, and scrolls the first problem into view.
class FieldErrors {
  final Map<String, String> _messages = {};
  final Map<String, GlobalKey> _keys = {};

  String? operator [](String field) => _messages[field];

  void operator []=(String field, String message) => _messages[field] = message;

  bool get isEmpty => _messages.isEmpty;

  bool get isNotEmpty => _messages.isNotEmpty;

  void clear() => _messages.clear();

  void remove(String field) => _messages.remove(field);

  /// A key to put on the field (or its row) so it can be scrolled to.
  GlobalKey keyFor(String field) => _keys.putIfAbsent(field, GlobalKey.new);

  /// After the next frame, scrolls the first field in [order] that has a
  /// message into view.
  void scrollToFirst(List<String> order) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final field in order) {
        if (_messages[field] == null) continue;
        final context = _keys[field]?.currentContext;
        if (context != null && context.mounted) {
          Scrollable.ensureVisible(
            context,
            alignment: 0.15,
            duration: const Duration(milliseconds: 250),
            curve: Curves.easeOut,
          );
        }
        return;
      }
    });
  }
}

/// A message in the style of a field's error text, for places that are not a
/// text field (a date row, a row of two fields).
class FieldErrorText extends StatelessWidget {
  const FieldErrorText(this.message, {super.key});

  final String? message;

  @override
  Widget build(BuildContext context) {
    final text = message;
    if (text == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
      child: Text(
        text,
        style: Theme.of(context).textTheme.bodySmall?.copyWith(
          color: Theme.of(context).colorScheme.error,
        ),
      ),
    );
  }
}
