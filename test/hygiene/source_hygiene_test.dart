import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Guards the rules that are easy to break by accident: no stray logging of
/// data, and no unfinished markers left in the code.
void main() {
  final files = [
    for (final entity in Directory('lib').listSync(recursive: true))
      if (entity is File &&
          entity.path.endsWith('.dart') &&
          !entity.path.endsWith('.g.dart'))
        entity,
  ];

  test('there is source to check', () => expect(files, isNotEmpty));

  test('only the logger prints, and it prints no data', () {
    final offenders = <String>[];
    for (final file in files) {
      if (file.path.endsWith('app_logger.dart')) continue;
      final text = file.readAsStringSync();
      if (RegExp(
        r'(^|[^\w.])(print|debugPrint)\(',
        multiLine: true,
      ).hasMatch(text)) {
        offenders.add(file.path);
      }
    }
    expect(offenders, isEmpty, reason: 'Use AppLogger instead of printing.');
  });

  test('no unfinished markers', () {
    final offenders = <String>[];
    for (final file in files) {
      final text = file.readAsStringSync();
      if (RegExp(r'\b(TODO|FIXME|XXX|HACK)\b').hasMatch(text)) {
        offenders.add(file.path);
      }
    }
    expect(offenders, isEmpty);
  });

  test('errors are never logged with their text', () {
    // `_log.error(name, e)` is fine: the logger prints only the type.
    final offenders = <String>[];
    for (final file in files) {
      final text = file.readAsStringSync();
      if (RegExp(r'_log\.(event|error)\([^)]*\$').hasMatch(text)) {
        offenders.add(file.path);
      }
    }
    expect(offenders, isEmpty, reason: 'No interpolated values in log calls.');
  });
}
