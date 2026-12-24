import 'dart:async';
import 'dart:convert';

import 'package:finance_planner/core/logging/app_logger.dart';
import 'package:finance_planner/core/theme/appearance_controller.dart';
import 'package:finance_planner/features/account/data/google_auth.dart';
import 'package:finance_planner/features/account/domain/account_models.dart';
import 'package:finance_planner/features/backup/data/google_drive_access.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

const AppLogger _log = AppLogger('account');

const String _cacheKey = 'google_account_profile';

/// The real Google sign-in. Tests override this.
final googleAuthProvider = Provider<GoogleAuth>(
  (ref) => const GoogleSignInService(),
);

/// Remembers the account's name, address and picture address so the profile
/// shows at once on the next start. Never a token or a password: those stay
/// with the Google sign-in SDK.
class AccountCache {
  const AccountCache(this._prefs);

  final SharedPreferences _prefs;

  GoogleAccount? read() {
    final raw = _prefs.getString(_cacheKey);
    if (raw == null) return null;
    try {
      final json = jsonDecode(raw);
      return json is Map<String, Object?> ? GoogleAccount.fromJson(json) : null;
    } on Object {
      return null;
    }
  }

  Future<void> write(GoogleAccount account) =>
      _prefs.setString(_cacheKey, jsonEncode(account.toJson()));

  Future<void> clear() => _prefs.remove(_cacheKey);
}

final accountCacheProvider = Provider<AccountCache>(
  (ref) => AccountCache(ref.watch(sharedPreferencesProvider)),
);

/// The one source of truth for who is signed in. More, Account Details and
/// Google Drive Sync all read this.
class AccountNotifier extends Notifier<AccountState> {
  @override
  AccountState build() {
    final cached = ref.read(accountCacheProvider).read();
    unawaited(Future<void>.microtask(restore));
    // With a remembered account the profile shows at once; otherwise a
    // neutral "checking" state, never a flash of Guest.
    return cached == null
        ? const AccountState(AccountStatus.initialising)
        : AccountState(AccountStatus.reconnecting, account: cached);
  }

  GoogleAuth get _auth => ref.read(googleAuthProvider);
  AccountCache get _cache => ref.read(accountCacheProvider);

  /// Looks for an earlier sign-in. Shows nothing and never asks the user.
  Future<void> restore() async {
    final known = state.account;
    try {
      final account = await _auth.restore().timeout(
        const Duration(seconds: 15),
      );
      if (!ref.mounted) return;
      if (account == null) {
        await _cache.clear();
        if (!ref.mounted) return;
        state = const AccountState(AccountStatus.notConnected);
        return;
      }
      await _settle(account);
    } on Object catch (e) {
      _log.error('restore', e);
      if (!ref.mounted) return;
      state = known == null
          ? const AccountState(AccountStatus.notConnected)
          : AccountState(
              AccountStatus.error,
              account: known,
              message:
                  'Your Google account could not be checked. Check the '
                  'connection and try again.',
            );
    }
  }

  /// Knows the account; finds out whether Drive is allowed.
  Future<void> _settle(GoogleAccount account) async {
    await _cache.write(account);
    if (!ref.mounted) return;
    try {
      final allowed = await _auth.hasDrivePermission();
      if (!ref.mounted) return;
      state = AccountState(
        allowed ? AccountStatus.connected : AccountStatus.needsDrivePermission,
        account: account,
      );
    } on Object catch (e) {
      _log.error('permission-check', e);
      if (!ref.mounted) return;
      state = AccountState(
        AccountStatus.error,
        account: account,
        message:
            'Google Drive access could not be checked. Check the connection '
            'and try again.',
      );
    }
  }

  /// Lets the user choose an account. Returns a message to show, or `null`
  /// on success. Never starts a restore.
  Future<String?> signIn() async {
    final before = state;
    state = AccountState(AccountStatus.reconnecting, account: before.account);
    try {
      final account = await _auth.signIn();
      await _settle(account);
      return null;
    } on AccountException catch (e) {
      if (!ref.mounted) return e.message;
      state = before.status == AccountStatus.initialising
          ? const AccountState(AccountStatus.notConnected)
          : before;
      return e.message;
    } on Object catch (e) {
      _log.error('sign-in', e);
      if (!ref.mounted) return 'Signing in to Google did not finish.';
      state = before.status == AccountStatus.initialising
          ? const AccountState(AccountStatus.notConnected)
          : before;
      return 'Signing in to Google did not finish.';
    }
  }

  /// Asks for Drive access for the account that is already signed in.
  Future<String?> allowDrive() async {
    final account = state.account;
    try {
      await _auth.requestDrivePermission();
      if (account != null) await _settle(account);
      return null;
    } on AccountException catch (e) {
      return e.message;
    } on Object catch (e) {
      _log.error('allow-drive', e);
      return 'Access to Google Drive was not allowed.';
    }
  }

  /// Signs out. Local data and backups already in Google Drive are not
  /// touched.
  Future<void> disconnect() async {
    try {
      await _auth.signOut();
    } on Object catch (e) {
      _log.error('sign-out', e);
    }
    await _cache.clear();
    if (!ref.mounted) return;
    state = const AccountState(AccountStatus.notConnected);
  }

  /// A Drive request found the sign-in no longer valid.
  void markExpired() {
    final account = state.account;
    if (account == null) return;
    state = AccountState(AccountStatus.expired, account: account);
  }

  /// A Drive request found Drive access not allowed.
  void markNeedsDrivePermission() {
    final account = state.account;
    if (account == null) return;
    state = AccountState(AccountStatus.needsDrivePermission, account: account);
  }
}

final accountProvider = NotifierProvider<AccountNotifier, AccountState>(
  AccountNotifier.new,
);
