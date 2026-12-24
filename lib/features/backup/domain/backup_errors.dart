/// Why a backup could not be read. Messages are shown to the user and never
/// contain amounts, names or file names.
sealed class BackupException implements Exception {
  const BackupException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// The password does not open the file (or the first part of it is damaged,
/// which looks the same from outside).
class BackupPasswordException extends BackupException {
  const BackupPasswordException()
    : super('The password is wrong, or the backup file is damaged.');
}

/// Not a backup file, cut short, changed, or unreadable.
class BackupFormatException extends BackupException {
  const BackupFormatException(super.message);
}

/// Made by a newer version of the app than this one.
class BackupTooNewException extends BackupException {
  const BackupTooNewException()
    : super(
        'This backup was made by a newer version of the app. '
        'Update the app and try again.',
      );
}

/// The backup is locked with a password and none was given.
class BackupPasswordRequiredException extends BackupException {
  const BackupPasswordRequiredException()
    : super('This backup is locked. Enter its password to open it.');
}
