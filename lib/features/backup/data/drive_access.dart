import 'dart:io';

import 'package:finance_planner/features/backup/domain/drive_models.dart';

/// The few Google Drive operations backups need, all inside the app's own
/// hidden folder (`appDataFolder`). An interface so tests need no network.
abstract interface class DriveBackupClient {
  /// Backups, newest first.
  Future<List<DriveBackupFile>> list();

  Future<DriveBackupFile> upload(File file, {required String name});

  Future<void> download(String id, File target);

  Future<void> delete(String id);

  /// Releases the connection.
  void close();
}

/// Signing in to Google and getting a [DriveBackupClient] for the account.
abstract interface class DriveAccess {
  /// The signed-in account's address, or `null` if none.
  Future<String?> currentAccount();

  /// Asks the user to pick an account and allow access to this app's hidden
  /// Drive folder. Must be called from a button press.
  Future<String> signIn();

  Future<void> signOut();

  /// A client for the signed-in account. Throws [DriveException] if there
  /// is none or access was not allowed.
  Future<DriveBackupClient> client();
}
