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
(`drive.appdata`) · 7d finalisation (done).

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

## 7e: Google account and Drive Sync redesign
Decisions (2026-12-22): Drive backups are plain files in the hidden
`appDataFolder` (no password; protected by the Google account; Google could
technically read them), restore on a new phone needs only the Google account.
Account state is separate from backup state. Signing in never restores.
- Delivery A: shared account state (`accountProvider`), profile header on
  More, Account Details, More > Google Drive Sync (account connection and Drive
  permission only), Drive card removed from Settings.
- Delivery B: passwordless backup/restore, backup status, history, restore
  list with metadata, safety copy, live apply.
- Delivery B (done): plain backup format `FPBP` (version byte, container, SHA-256
  trailer: integrity, not secrecy); old password-locked `FPBK` backups still
  restore (password asked only for those). Drive backup records history only
  after the stored size matches what was sent; a failed attempt never changes
  the last successful backup. Restore: manual list, details, exact warning
  dialog, staged and checked first, swap with roll-back, automatic safety copy
  and "Go back". Applied live: the app shows a "Restoring" screen
  (`restoreInProgressProvider`), closes the database, runs the same swap as at
  startup, then reopens it. Theme (SharedPreferences) travels in
  `preferences.json`. App version comes from `package_info_plus`.

## 7d: finalisation

- About & privacy screen (Settings): version, what is stored, what can leave
  the device, permissions, licences. Its text is data (`privacyPoints`) with a
  test.
- `test/hygiene/source_hygiene_test.dart` fails if code prints outside
  `AppLogger`, leaves TODO/FIXME markers or interpolates values into log calls.
- README rewritten for the current app; `docs/release-notes.md` and
  `docs/release-checklist.md` added.
- Sweep result: no placeholders in use (`PlaceholderScreen` is unused and can
  be deleted), logger prints event names and error types only, debug builds
  only, no error text shown to users comes from raw exceptions.
