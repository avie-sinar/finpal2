/// A backup stored in the app's hidden Google Drive folder.
class DriveBackupFile {
  const DriveBackupFile({
    required this.id,
    required this.name,
    required this.sizeBytes,
    required this.modifiedUtcMillis,
  });

  final String id;
  final String name;
  final int sizeBytes;
  final int modifiedUtcMillis;
}

/// Something went wrong talking to Google. The message is meant for the
/// user and never contains names, amounts or file names.
class DriveException implements Exception {
  const DriveException(this.message);

  final String message;

  @override
  String toString() => message;
}
