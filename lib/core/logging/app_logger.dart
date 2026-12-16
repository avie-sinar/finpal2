import 'package:flutter/foundation.dart';

/// Logger that cannot leak financial data.
///
/// Callers pass an event name and an optional machine code. Free text is
/// scrubbed of anything that looks like an amount before it is printed, and
/// nothing is printed in release builds.
class AppLogger {
  const AppLogger(this.tag);

  final String tag;

  static final RegExp _amountLike = RegExp(
    r'(RM|MYR|\$)?\s?\d[\d,]*(\.\d+)?',
    caseSensitive: false,
  );

  /// Replaces digits sequences with `#` so amounts and numbers are removed.
  @visibleForTesting
  static String scrub(String text) => text.replaceAll(_amountLike, '#');

  void event(String name, {String? code}) {
    if (!kDebugMode) return;
    debugPrint('[$tag] $name${code == null ? '' : ' ($code)'}');
  }

  void error(String name, Object error) {
    if (!kDebugMode) return;
    debugPrint('[$tag] $name: ${scrub(error.runtimeType.toString())}');
  }
}
