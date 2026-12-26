import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:extension_google_sign_in_as_googleapis_auth/extension_google_sign_in_as_googleapis_auth.dart';
import 'package:finance_planner/core/logging/app_logger.dart';
import 'package:finance_planner/features/account/data/google_auth.dart';
import 'package:finance_planner/features/account/domain/account_models.dart';
import 'package:finance_planner/features/backup/data/drive_access.dart';
import 'package:finance_planner/features/backup/domain/drive_models.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:googleapis/drive/v3.dart' as drive;
import 'package:googleapis_auth/googleapis_auth.dart' show AuthClient;
import 'package:shared_preferences/shared_preferences.dart';

const AppLogger _log = AppLogger('google-drive');

/// Only the app's own hidden folder: the app cannot see any other file in
/// the user's Drive, and nothing else can see these.
const List<String> driveScopes = [drive.DriveApi.driveAppdataScope];

/// The OAuth "web" client ID of the Google Cloud project, given at build time
/// with `--dart-define=GOOGLE_SERVER_CLIENT_ID=...` (see the setup notes).
const String _serverClientId = String.fromEnvironment(
  'GOOGLE_SERVER_CLIENT_ID',
);

Future<void>? _initialised;

Future<void> _ensureInitialised() =>
    _initialised ??= GoogleSignIn.instance.initialize(
      serverClientId: _serverClientId.isEmpty ? null : _serverClientId,
    );

/// Real Google sign-in and Drive access, on `google_sign_in` 7. The SDK keeps
/// the session and refreshes access tokens; this app stores no tokens and no
/// passwords. Needs the Google Cloud setup in `docs/google-drive-setup.md`.
class GoogleSignInService implements GoogleAuth, DriveAccess {
  const GoogleSignInService();

  // On Android, every lightweight sign-in check can flash Google's "Signing
  // in" sheet. So the signed-in user is kept for the life of the app and the
  // check runs at most once, and only when Google is actually needed. What
  // the profile and the Drive permission were last time is remembered, so
  // opening the app shows them without asking Google anything.
  static GoogleSignInAccount? _user;
  static Future<GoogleSignInAccount?>? _pending;

  static const String _knownKey = 'google_known_account';
  static const String _allowedKey = 'google_drive_allowed';

  GoogleAccount _account(GoogleSignInAccount user) => GoogleAccount(
    email: user.email,
    displayName: user.displayName,
    photoUrl: user.photoUrl,
  );

  Future<GoogleSignInAccount?> _signedIn() {
    final user = _user;
    if (user != null) return Future.value(user);
    return _pending ??= _lightweight().whenComplete(() => _pending = null);
  }

  Future<GoogleSignInAccount?> _lightweight() async {
    await _ensureInitialised();
    final Future<GoogleSignInAccount?>? attempt = GoogleSignIn.instance
        .attemptLightweightAuthentication();
    final user = attempt == null ? null : await attempt;
    _user = user;
    return user;
  }

  Future<GoogleAccount?> _knownAccount() async {
    try {
      final raw = (await SharedPreferences.getInstance()).getString(_knownKey);
      if (raw == null) return null;
      final json = jsonDecode(raw);
      return json is Map<String, Object?> ? GoogleAccount.fromJson(json) : null;
    } on Object {
      return null;
    }
  }

  Future<void> _remember(GoogleAccount account) async {
    try {
      await (await SharedPreferences.getInstance()).setString(
        _knownKey,
        jsonEncode(account.toJson()),
      );
    } on Object catch (e) {
      _log.error('remember', e);
    }
  }

  Future<bool?> _knownAllowed() async {
    try {
      return (await SharedPreferences.getInstance()).getBool(_allowedKey);
    } on Object {
      return null;
    }
  }

  Future<void> _rememberAllowed(bool allowed) async {
    try {
      await (await SharedPreferences.getInstance()).setBool(
        _allowedKey,
        allowed,
      );
    } on Object catch (e) {
      _log.error('remember-allowed', e);
    }
  }

  @override
  Future<GoogleAccount?> restore() async {
    final current = _user;
    if (current != null) return _account(current);
    // An account seen before is shown without asking Google; a Drive request
    // finds out later whether the sign-in still holds.
    final known = await _knownAccount();
    if (known != null) return known;
    final user = await _signedIn();
    if (user == null) return null;
    final account = _account(user);
    await _remember(account);
    return account;
  }

  @override
  Future<GoogleAccount> signIn() async {
    try {
      await _ensureInitialised();
      if (!GoogleSignIn.instance.supportsAuthenticate()) {
        throw const AccountException(
          'Google sign-in is not available on this device.',
        );
      }
      final user = await GoogleSignIn.instance.authenticate(
        scopeHint: driveScopes,
      );
      _user = user;
      final account = _account(user);
      await _remember(account);
      return account;
    } on AccountException {
      rethrow;
    } on Object catch (e) {
      _log.error('sign-in', e);
      throw const AccountException(
        'Signing in to Google did not finish. Try again, and check the '
        'Google setup if it keeps failing.',
      );
    }
  }

  @override
  Future<bool> hasDrivePermission() async {
    if (_user == null) {
      final remembered = await _knownAllowed();
      if (remembered != null) return remembered;
    }
    final user = await _signedIn();
    if (user == null) return false;
    final authorization = await user.authorizationClient.authorizationForScopes(
      driveScopes,
    );
    final allowed = authorization != null;
    await _rememberAllowed(allowed);
    return allowed;
  }

  @override
  Future<void> requestDrivePermission() async {
    try {
      final user = await _signedIn();
      if (user == null) {
        throw const AccountException('Connect your Google account first.');
      }
      await user.authorizationClient.authorizeScopes(driveScopes);
      await _rememberAllowed(true);
    } on AccountException {
      rethrow;
    } on Object catch (e) {
      _log.error('permission', e);
      throw const AccountException(
        'Access to Google Drive was not allowed. You can try again.',
      );
    }
  }

  @override
  Future<void> signOut() async {
    _user = null;
    _pending = null;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_knownKey);
      await prefs.remove(_allowedKey);
    } on Object catch (e) {
      _log.error('forget', e);
    }
    await _ensureInitialised();
    await GoogleSignIn.instance.signOut();
  }

  @override
  Future<DriveBackupClient> client() async {
    final GoogleSignInAccount? user;
    try {
      user = await _signedIn();
    } on Object catch (e) {
      _log.error('client', e);
      throw const DriveException(
        'Google Drive could not be reached.',
        kind: DriveErrorKind.network,
      );
    }
    if (user == null) {
      throw const DriveException(
        'Your Google sign-in has expired. Connect your account again.',
        kind: DriveErrorKind.authExpired,
      );
    }
    final GoogleSignInClientAuthorization? authorization;
    try {
      authorization = await user.authorizationClient.authorizationForScopes(
        driveScopes,
      );
    } on Object catch (e) {
      _log.error('client-auth', e);
      throw const DriveException(
        'Google Drive access could not be checked.',
        kind: DriveErrorKind.authExpired,
      );
    }
    if (authorization == null) {
      await _rememberAllowed(false);
      throw const DriveException(
        'Allow this app to use its Google Drive folder first.',
        kind: DriveErrorKind.permission,
      );
    }
    return GoogleDriveBackupClient(
      authorization.authClient(scopes: driveScopes),
    );
  }
}

/// [DriveBackupClient] on the Google Drive API, limited to `appDataFolder`.
class GoogleDriveBackupClient implements DriveBackupClient {
  GoogleDriveBackupClient(this._http) : _api = drive.DriveApi(_http);

  final AuthClient _http;
  final drive.DriveApi _api;

  static const String _fields = 'id,name,size,modifiedTime,appProperties';

  DriveBackupFile _file(drive.File f) {
    final props = f.appProperties ?? const <String, String>{};
    return DriveBackupFile(
      id: f.id ?? '',
      name: f.name ?? '',
      sizeBytes: int.tryParse(f.size ?? '') ?? 0,
      modifiedUtcMillis: f.modifiedTime?.millisecondsSinceEpoch ?? 0,
      appVersion: props['appVersion'],
      schemaVersion: int.tryParse(props['schema'] ?? ''),
      formatVersion: int.tryParse(props['format'] ?? ''),
      locked: props['locked'] == null ? null : props['locked'] == 'true',
    );
  }

  Never _fail(Object e) {
    if (e is DriveException) throw e;
    _log.error('request', e);
    if (e is drive.DetailedApiRequestError) {
      if (e.status == 401) {
        throw const DriveException(
          'Your Google sign-in has expired. Connect your account again.',
          kind: DriveErrorKind.authExpired,
        );
      }
      final full = e.errors.any(
        (x) => (x.reason ?? '').contains('storageQuota'),
      );
      if (full) {
        throw const DriveException(
          'Your Google Drive is full. Free some space and try again.',
          kind: DriveErrorKind.storageFull,
        );
      }
      if (e.status == 403) {
        throw const DriveException(
          'Google Drive refused the request. Check that this app is allowed '
          'to use its Drive folder.',
          kind: DriveErrorKind.permission,
        );
      }
    }
    if (e is SocketException || e is TimeoutException) {
      throw const DriveException(
        'Google Drive could not be reached. Check the connection and try '
        'again.',
        kind: DriveErrorKind.network,
      );
    }
    throw const DriveException('Google Drive could not be reached.');
  }

  @override
  Future<List<DriveBackupFile>> list() async {
    try {
      final found = <DriveBackupFile>[];
      String? page;
      do {
        final result = await _api.files.list(
          spaces: 'appDataFolder',
          q: 'trashed = false',
          orderBy: 'modifiedTime desc',
          pageSize: 100,
          pageToken: page,
          $fields: 'nextPageToken,files($_fields)',
        );
        found.addAll((result.files ?? const <drive.File>[]).map(_file));
        page = result.nextPageToken;
      } while (page != null);
      return found;
    } on Object catch (e) {
      _fail(e);
    }
  }

  @override
  Future<DriveBackupFile> upload(
    File file, {
    required String name,
    Map<String, String> properties = const {},
  }) async {
    try {
      final created = await _api.files.create(
        drive.File(
          name: name,
          parents: ['appDataFolder'],
          appProperties: properties,
        ),
        uploadMedia: drive.Media(file.openRead(), await file.length()),
        uploadOptions: drive.ResumableUploadOptions(),
        $fields: _fields,
      );
      return _file(created);
    } on Object catch (e) {
      _fail(e);
    }
  }

  @override
  Future<void> download(String id, File target) async {
    try {
      final media =
          await _api.files.get(
                id,
                downloadOptions: drive.DownloadOptions.fullMedia,
              )
              as drive.Media;
      final sink = target.openWrite();
      try {
        await sink.addStream(media.stream);
      } finally {
        await sink.close();
      }
    } on Object catch (e) {
      _fail(e);
    }
  }

  @override
  Future<void> delete(String id) async {
    try {
      await _api.files.delete(id);
    } on Object catch (e) {
      _fail(e);
    }
  }

  @override
  void close() => _http.close();
}
