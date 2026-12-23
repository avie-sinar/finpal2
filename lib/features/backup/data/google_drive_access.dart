import 'dart:async';
import 'dart:io';

import 'package:extension_google_sign_in_as_googleapis_auth/extension_google_sign_in_as_googleapis_auth.dart';
import 'package:finance_planner/core/logging/app_logger.dart';
import 'package:finance_planner/features/backup/data/drive_access.dart';
import 'package:finance_planner/features/backup/domain/drive_models.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:googleapis/drive/v3.dart' as drive;
import 'package:googleapis_auth/googleapis_auth.dart' show AuthClient;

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

/// Real Google sign-in. Needs the Google Cloud setup described in
/// `docs/google-drive-setup.md`; without it, signing in reports a
/// configuration problem.
class GoogleDriveAccess implements DriveAccess {
  const GoogleDriveAccess();

  @override
  Future<String?> currentAccount() async {
    try {
      await _ensureInitialised();
      final user = await GoogleSignIn.instance
          .attemptLightweightAuthentication();
      return user?.email;
    } on Object catch (e) {
      _log.error('current', e);
      return null;
    }
  }

  @override
  Future<String> signIn() async {
    try {
      await _ensureInitialised();
      if (!GoogleSignIn.instance.supportsAuthenticate()) {
        throw const DriveException(
          'Google sign-in is not available on this device.',
        );
      }
      final user = await GoogleSignIn.instance.authenticate(
        scopeHint: driveScopes,
      );
      await user.authorizationClient.authorizeScopes(driveScopes);
      return user.email;
    } on DriveException {
      rethrow;
    } on Object catch (e) {
      _log.error('sign-in', e);
      throw const DriveException(
        'Signing in to Google did not finish. Check the Google setup and '
        'try again.',
      );
    }
  }

  @override
  Future<void> signOut() async {
    try {
      await _ensureInitialised();
      await GoogleSignIn.instance.signOut();
    } on Object catch (e) {
      _log.error('sign-out', e);
    }
  }

  @override
  Future<DriveBackupClient> client() async {
    try {
      await _ensureInitialised();
      final user = await GoogleSignIn.instance
          .attemptLightweightAuthentication();
      if (user == null) {
        throw const DriveException('Connect Google Drive first.');
      }
      final authorization =
          await user.authorizationClient.authorizationForScopes(driveScopes) ??
          await user.authorizationClient.authorizeScopes(driveScopes);
      return GoogleDriveBackupClient(
        authorization.authClient(scopes: driveScopes),
      );
    } on DriveException {
      rethrow;
    } on Object catch (e) {
      _log.error('client', e);
      throw const DriveException(
        'Access to Google Drive was not allowed. Connect it again.',
      );
    }
  }
}

/// [DriveBackupClient] on the Google Drive API, limited to `appDataFolder`.
class GoogleDriveBackupClient implements DriveBackupClient {
  GoogleDriveBackupClient(this._http) : _api = drive.DriveApi(_http);

  final AuthClient _http;
  final drive.DriveApi _api;

  static const String _fields = 'id,name,size,modifiedTime';

  DriveBackupFile _file(drive.File f) => DriveBackupFile(
    id: f.id ?? '',
    name: f.name ?? '',
    sizeBytes: int.tryParse(f.size ?? '') ?? 0,
    modifiedUtcMillis: f.modifiedTime?.millisecondsSinceEpoch ?? 0,
  );

  Never _fail(Object e) {
    if (e is DriveException) throw e;
    _log.error('request', e);
    if (e is drive.DetailedApiRequestError) {
      if (e.status == 401) {
        throw const DriveException(
          'The Google sign-in has expired. Connect Google Drive again.',
        );
      }
      if (e.status == 403) {
        throw const DriveException(
          'Google Drive refused the request. It may be full, or access was '
          'not allowed.',
        );
      }
    }
    if (e is SocketException || e is TimeoutException) {
      throw const DriveException(
        'Google Drive could not be reached. Check the connection and try '
        'again.',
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
  Future<DriveBackupFile> upload(File file, {required String name}) async {
    try {
      final created = await _api.files.create(
        drive.File(name: name, parents: ['appDataFolder']),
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
