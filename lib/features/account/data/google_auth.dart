import 'package:finance_planner/features/account/domain/account_models.dart';

/// Signing in to Google. An interface so tests need no Google.
///
/// Signing in and Drive permission are separate: a signed-in account may
/// still need to allow this app to use its Drive folder.
abstract interface class GoogleAuth {
  /// The account from an earlier sign-in, without showing anything; `null`
  /// if there is none.
  Future<GoogleAccount?> restore();

  /// Lets the user choose an account. Only from a button press.
  Future<GoogleAccount> signIn();

  /// Whether the signed-in account has allowed this app's Drive folder.
  Future<bool> hasDrivePermission();

  /// Asks for Drive access without choosing an account again. Only from a
  /// button press.
  Future<void> requestDrivePermission();

  Future<void> signOut();
}
