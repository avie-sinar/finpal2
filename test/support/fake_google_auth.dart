import 'dart:async';

import 'package:finance_planner/features/account/data/google_auth.dart';
import 'package:finance_planner/features/account/domain/account_models.dart';

/// The account the fake signs in as.
const GoogleAccount avie = GoogleAccount(
  email: 'avie@example.com',
  displayName: 'Avie Sinar',
  photoUrl: 'https://example.com/avie.png',
);

class FakeGoogleAuth implements GoogleAuth {
  GoogleAccount? session;
  bool drivePermission = true;
  Object? restoreError;
  Object? permissionCheckError;
  Object? signInError;
  Object? permissionRequestError;
  GoogleAccount signInAccount = avie;
  Completer<void>? restoreGate;
  int signIns = 0;
  int signOuts = 0;
  int restores = 0;

  @override
  Future<GoogleAccount?> restore() async {
    restores++;
    await restoreGate?.future;
    if (restoreError != null) throw restoreError!;
    return session;
  }

  @override
  Future<GoogleAccount> signIn() async {
    signIns++;
    if (signInError != null) throw signInError!;
    session = signInAccount;
    return signInAccount;
  }

  @override
  Future<bool> hasDrivePermission() async {
    if (permissionCheckError != null) throw permissionCheckError!;
    return drivePermission;
  }

  @override
  Future<void> requestDrivePermission() async {
    if (permissionRequestError != null) throw permissionRequestError!;
    drivePermission = true;
  }

  @override
  Future<void> signOut() async {
    signOuts++;
    session = null;
  }
}
