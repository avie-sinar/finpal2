/// The Google account shown in the app. Only what Google gives for display;
/// never a token or a password.
class GoogleAccount {
  const GoogleAccount({required this.email, this.displayName, this.photoUrl});

  factory GoogleAccount.fromJson(Map<String, Object?> json) => GoogleAccount(
    email: json['email']! as String,
    displayName: json['name'] as String?,
    photoUrl: json['photo'] as String?,
  );

  final String email;
  final String? displayName;
  final String? photoUrl;

  /// The name to show: the display name, or the address if there is none.
  String get name {
    final value = displayName?.trim();
    return value == null || value.isEmpty ? email : value;
  }

  Map<String, Object?> toJson() => {
    'email': email,
    'name': displayName,
    'photo': photoUrl,
  };
}

/// How the Google account stands. This is about the account only; whether
/// data has been backed up is a separate matter.
enum AccountStatus {
  /// Checking for an earlier sign-in at startup.
  initialising,

  /// No account: the app is used as a guest.
  notConnected,

  /// Signed in and allowed to use the app's Drive folder.
  connected,

  /// Signing in or checking again.
  reconnecting,

  /// The earlier sign-in is no longer valid.
  expired,

  /// Signed in, but Drive access has not been allowed yet.
  needsDrivePermission,

  /// Something went wrong checking the account.
  error,
}

class AccountState {
  const AccountState(this.status, {this.account, this.message});

  final AccountStatus status;

  /// The account, when known. Present while reconnecting and on errors, so
  /// the profile does not flicker to Guest.
  final GoogleAccount? account;

  /// What to tell the user, for [AccountStatus.error].
  final String? message;

  bool get isLoading =>
      status == AccountStatus.initialising ||
      status == AccountStatus.reconnecting;

  /// Drive backups can be used.
  bool get canUseDrive => status == AccountStatus.connected;
}

/// A problem with signing in, in words for the user.
class AccountException implements Exception {
  const AccountException(this.message);

  final String message;

  @override
  String toString() => message;
}
