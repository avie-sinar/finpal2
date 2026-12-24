import 'package:flutter_riverpod/flutter_riverpod.dart';

/// True while a restore is replacing the data in place. The app shows a
/// plain "restoring" screen then, so nothing reads the database underneath.
class RestoreGate extends Notifier<bool> {
  @override
  bool build() => false;

  // ignore: use_setters_to_change_properties
  void set({required bool active}) => state = active;
}

final restoreInProgressProvider = NotifierProvider<RestoreGate, bool>(
  RestoreGate.new,
);
