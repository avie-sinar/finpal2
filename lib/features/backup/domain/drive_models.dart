import 'package:finance_planner/core/errors/result.dart';

/// A backup stored in the app's hidden Google Drive folder.
class DriveBackupFile {
  const DriveBackupFile({
    required this.id,
    required this.name,
    required this.sizeBytes,
    required this.modifiedUtcMillis,
    this.appVersion,
    this.schemaVersion,
    this.formatVersion,
    this.locked,
  });

  final String id;
  final String name;
  final int sizeBytes;
  final int modifiedUtcMillis;

  /// What the backup says about itself, kept with the file in Drive. `null`
  /// for backups made before this was recorded.
  final String? appVersion;
  final int? schemaVersion;
  final int? formatVersion;

  /// Whether it needs a password (`null` if not recorded).
  final bool? locked;
}

/// What kind of problem Google reported, so the screens can offer the right
/// next step.
enum DriveErrorKind {
  /// Not signed in, or the sign-in has expired.
  authExpired,

  /// Signed in, but this app has not been allowed to use its Drive folder.
  permission,

  /// Google Drive has no room left.
  storageFull,

  /// No connection.
  network,

  other,
}

/// Something went wrong talking to Google. The message is meant for the
/// user and never contains names, amounts or file names.
class DriveException implements Exception {
  const DriveException(this.message, {this.kind = DriveErrorKind.other});

  final String message;
  final DriveErrorKind kind;

  @override
  String toString() => message;
}

/// A failure that came from Google, with what kind it was.
class DriveFailure extends StorageFailure {
  const DriveFailure(super.message, this.kind);

  final DriveErrorKind kind;
}
