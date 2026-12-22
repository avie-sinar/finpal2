# ADR 0007: Phase 7 backup and restore

## Decisions
- One backup file: the database plus every stored receipt file. Manual only.
- Protected by a password the user chooses. Lost password = unreadable backup.
- Restore replaces everything on the phone; a safety copy of the current data
  is kept first and can be restored (undo).
- The same file format is used for a local file and for Google Drive (7c).

## Format (`.fpbk`)
Header (41 bytes, authenticated): magic `FPBK`, version, PBKDF2-HMAC-SHA256
iterations, salt, base nonce, chunk size. Body: AES-256-GCM in chunks
(default 1 MiB), each with its own nonce (base nonce XOR chunk index) and
additional data (header, index, final flag), so reordering, truncating or
appending is detected. Inside: `manifest.json`, `database.sqlite`
(`VACUUM INTO` snapshot), `store/<relative path>`. Temporary scans (`tmp/`)
are not included.

## Restore
1. Stage: decrypt into `staged/`, check paths, schema version and database
   integrity. Nothing live is touched.
2. Mark pending. The swap runs at the next app start, before the database
   opens (`applyPendingRestore`), so no open connection is replaced.
3. Swap: current data moves to `previous/`, staged data is installed, then
   `previous/` becomes `safety/`. Failure or interruption rolls back; the
   staged data is kept for another try.

## Rules
- Error messages never contain amounts, names or file names.
- A wrong password is told apart from a damaged file only on the first chunk.
- Backups from a newer schema are refused.

## Delivery
7a engine (no screens) · 7b screens and local file · 7c Google Drive
(`drive.appdata`) · 7d finalisation.

## 7b notes
- Screens: Settings > Backup & restore. Backup and restore run in a background
  isolate (key derivation is deliberately slow); the screen shows progress.
- The backup is verified (re-read and decrypted) before it is offered.
- The file goes out through the share sheet (Drive, Files, other apps); the
  app itself uploads nothing. It stays in the app's work folder until the next
  backup replaces it, because the receiving app may still be reading it.
- A restore is prepared and confirmed on screen, then applied when the app is
  next started (`applyPendingRestoreOnStart` at the top of `main()`). The
  screen asks the user to close and reopen the app.
- Password: at least 8 characters, entered twice when making a backup.
- `BackupHistory` records each attempt (ok or failed, size, schema version).

## 7c notes (Google Drive)
- Same encrypted file as the local backup, uploaded to Drive's hidden
  `appDataFolder` (scope `drive.appdata` only). Google never sees the
  password or readable data.
- The three newest backups are kept on Drive; older ones are removed after a
  new upload succeeds. The screen says so.
- Restore from Drive downloads the chosen file, then goes through the same
  password check, preview, confirmation and swap-on-restart as a local file.
  The downloaded copy is deleted afterwards.
- `DriveAccess` and `DriveBackupClient` are interfaces; only
  `google_drive_access.dart` touches Google packages, so tests use fakes.
- Setup of the Google Cloud project: `docs/google-drive-setup.md`.
