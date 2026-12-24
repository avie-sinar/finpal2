# Finance Planner

Personal finance, receipt manager and commitment planner. Flutter, offline
first, Android first (iOS later). Your data stays on the phone; Google Drive
backup is optional and only runs when you choose.

## Features

| Area | What it does |
| --- | --- |
| Transactions | Income, expenses and transfers in several currencies (default MYR), search, filters, undo after delete |
| Accounts and categories | Cash, banks, cards, wallets; editable categories |
| Receipts and documents | Scan or import (camera, gallery, PDF), on-device text reading (ML Kit), review screen, library with search and duplicate detection, share as PDF or images |
| Commitments | Recurring bills and instalments, mark paid (full or part), skip, undo, reminders |
| Budgets and planner | Monthly category limits with alerts, monthly plan (income, commitments, planned spending, savings targets) |
| Reports | Spending by category, income against expenses, month comparison, CSV and PDF export |
| Backup and restore | One file with everything; local file backup (password) and Google Drive backup (no password), manual only, safe restore with automatic safety copy and undo |
| Google account | Sign in from More; account state is separate from backup state; signing in never restores anything |
| Appearance | Theme, colours, corner radius, density, text size, navigation labels |

Money is stored as whole minor units (sen, cents). There is no server.

## Run it

```sh
flutter pub get
dart run build_runner build --delete-conflicting-outputs   # Drift code
flutter analyze
flutter test
flutter run
```

Notes:

* The generated `*.g.dart` files are not committed; run `build_runner` after a
  fresh clone and after any change to `lib/core/database/`.
* Database tests use the SQLite library on your computer. On Ubuntu or WSL:
  `sudo apt install libsqlite3-dev`.
* Flutter 3.47 or newer: use `package:material_ui/material_ui.dart` instead of
  `package:flutter/material.dart`. The analyzer flags the old import.
* Packages used beyond Flutter and Riverpod/GoRouter/Drift: `shared_preferences`,
  `path`, `path_provider`, `crypto`, `cryptography`, `uuid`, `pdf`, `pdfx`,
  `file_picker`, `image_picker`, `share_plus`, `fl_chart`, `timezone`,
  `flutter_local_notifications`, `google_mlkit_text_recognition`,
  `google_mlkit_document_scanner`, `package_info_plus`, `google_sign_in`,
  `googleapis`, `googleapis_auth`, `extension_google_sign_in_as_googleapis_auth`.
  Add any that `flutter pub get` says are missing with `flutter pub add <name>`.

## Setup that needs you

* **Reminder notifications:** `docs/android-notifications.md`.
* **Google Drive backup:** `docs/google-drive-setup.md` (Google Cloud project,
  consent screen, Android OAuth client with your SHA-1, and the Web client ID
  passed as `--dart-define=GOOGLE_SERVER_CLIENT_ID=...`). Without it the app
  works fully; the Drive screen simply cannot sign in.
* **Release build:** `docs/release-checklist.md`.

## Layout

```
lib/app/            app root, router, startup gate, navigation shell
lib/core/           money, database, theme, sync clock, logging, shared widgets
lib/features/       one folder per feature (domain / data / presentation)
test/               mirrors lib/; test/hygiene guards logging and markers
docs/adr/           architecture decision records (one per phase)
tool/               receipt_accuracy.dart (parser accuracy report)
```

Clean architecture, feature-first. State with Riverpod (`Notifier`, no code
generation), routing with GoRouter, storage with Drift/SQLite.

## Testing notes

* Real database or file work inside `testWidgets` can hang; use fakes or
  provider overrides there. Plain `test()` may use temporary directories.
* Widget tests that draw cards need `AppTheme.build(const AppearanceSettings(),
  Brightness.light)` as the theme.
* A few log lines in test output are expected: `[backup] create: StateError`,
  `[account] ...: _Exception`, and "Helvetica has no Unicode support" from the
  PDF package.

## Privacy

See Settings > About & privacy in the app. In short: data stays on the device,
receipts are read on the device, nothing is tracked, and Drive backups are
unencrypted files in your own hidden Drive app folder, protected by your Google
account. The logger prints only event names and error types, and only in debug
builds.

## Known limits

* Parser accuracy has only been measured on synthetic receipts. Tuning needs a
  set of real, anonymised OCR texts (`dart run tool/receipt_accuracy.dart <folder>`).
* The PDF export uses Noto Sans (Latin, Greek, Cyrillic, Vietnamese) and, only
  when a name contains Chinese, Japanese or Korean characters, Noto Sans SC.
  Arabic, Thai, Hindi and other scripts are not covered. The fonts are in
  `assets/fonts/` (SIL Open Font License, text in `OFL.txt`) and must be listed
  under `flutter: assets:` in `pubspec.yaml`. Removing `NotoSansSC-Regular.ttf`
  saves about 10 MB of app size; Chinese names then print blank.
* Restoring a backup from Drive swaps the data while the app runs; restoring
  from a local file applies on the next start. Both keep a safety copy.
* iOS is untested.
