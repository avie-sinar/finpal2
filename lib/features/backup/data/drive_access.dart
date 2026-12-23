import 'dart:io';

import 'package:finance_planner/features/backup/domain/drive_models.dart';

/// The few Google Drive operations backups need, all inside the app's own
/// hidden folder (`appDataFolder`). An interface so tests need no network.
abstract interface class DriveBackupClient {
  /// Backups, newest first.
  Future<List<DriveBackupFile>> list();

  /// Stores [file] and returns it as Drive now holds it. [properties] are
  /// kept with the file (a short description of the backup).
  Future<DriveBackupFile> upload(
    File file, {
    required String name,
    Map<String, String> properties = const {},
  });

  Future<void> download(String id, File target);

  Future<void> delete(String id);

  /// Releases the connection.
  void close();
}

/// Gives backups a [DriveBackupClient] for the signed-in Google account.
/// Signing in itself is `GoogleAuth` (account feature).
abstract interface class DriveAccess {
  /// A client for the signed-in account. Throws [DriveException] if there is
  /// none (`authExpired`) or Drive access was not allowed (`permission`).
  /// Never opens a sign-in screen: that only happens on a button press.
  Future<DriveBackupClient> client();
}
