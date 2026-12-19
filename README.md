# Finance Planner

Personal finance, receipt manager and commitment planner. Flutter, offline
first, Android first.

## Status: Phase 1 (foundation), not yet verified

This code was written in a workspace without a Flutter SDK and without access
to pub.dev, so it has never been compiled, analysed or tested. Treat it as a
first draft until the steps below pass.

## First run

```sh
cd finance_planner
flutter create --platforms=android,ios --project-name finance_planner .
flutter pub get
dart run build_runner build --delete-conflicting-outputs
flutter analyze
flutter test
flutter run
```

* Newer Flutter (3.47+) deprecates `package:flutter/material.dart`. Migrate
  with `flutter pub add material_ui` and
  `dart fix --apply --code=migrate_design_widgets`. If `FontFeature` becomes
  undefined in `money_text.dart`, add `import 'dart:ui' show FontFeature;`.
* The database tests run against the SQLite library installed on your
  computer. On Ubuntu or WSL, install it with
  `sudo apt install libsqlite3-dev` (error: `libsqlite3.so` not found).
* Delete the template's `test/widget_test.dart`; it tests the template app.
* `flutter create .` adds the `android/` and `ios/` folders; it keeps the
  existing `lib/`, `test/` and `pubspec.yaml`. If it overwrites
  `lib/main.dart`, restore the one from this project.
* `pubspec.yaml` versions were written from memory. If `pub get` reports a
  conflict, relax the constraint it names, then tell the assistant what changed.
* `build_runner` generates `app_database.g.dart`. Without it nothing compiles.
* After `flutter create`, set `android:allowBackup="false"` on the
  `<application>` element in `android/app/src/main/AndroidManifest.xml` so the
  OS does not copy the financial database to cloud backups.

## What exists

| Area | State |
| --- | --- |
| Project, lints, folder structure | Done |
| `Money`, money maths, formatter | Done, unit tested |
| Hybrid logical clock | Done, unit tested |
| Drift schema v1 (23 tables), constraints, partial unique indexes | Done, database tests |
| Migration scaffold | Done (no steps needed at v1) |
| Theme engine, presets, appearance screen, persistence | Done, unit and widget tests |
| Router with five-tab shell and quick actions | Done; tab contents are labelled placeholders |
| Everything else | Later phases (see `docs/adr/` and the architecture proposal) |

## Layout

```
lib/app/            app root, router, startup gate
lib/core/           money, database, theme, sync clock, logging, shared widgets
lib/features/       one folder per feature (more, settings so far)
test/               mirrors lib/
docs/adr/           architecture decision records
```

## Phase 2

Phase 2 adds categories, accounts, transactions, search and a minimal
dashboard. No schema changed, so after pulling it you only need:

```bash
flutter analyze && flutter test
```

See `docs/adr/0002-phase-2-core-finance.md` for the decisions and the points
to confirm.

## Phase 3a

Adds the pure-Dart receipt parser (`lib/features/documents/domain/receipt_parser/`),
12 synthetic fixtures and an accuracy tool. No schema changes and no new
packages.

```bash
flutter analyze && flutter test
dart run tool/receipt_accuracy.dart test/fixtures/receipts   # or a folder of real OCR text
```

The fixtures are synthetic, so the report is a regression check, not a measure
of real-world accuracy. See `docs/adr/0003-phase-3-receipts.md`.

## Phase 3b

Adds the file store, document repository (save, search, duplicates, link,
delete and undo) and the Documents library screens. No schema change, but
three packages are new:

```bash
flutter pub add crypto path path_provider
flutter analyze && flutter test
```

Adding documents from the app arrives in 3c. See
`docs/adr/0003-phase-3-receipts.md`.

## Schema 2

Adds `document_pages.original_file_id` (keeps the untouched original of an
edited page). After unzipping, regenerate the Drift code:

```bash
dart run build_runner build --delete-conflicting-outputs
flutter analyze && flutter test
```

Existing databases upgrade automatically on first start.

## Phase 3c (first half)

Scan or import a receipt, review what was read, save it as a document and an
expense. New packages and Android notes:

```bash
flutter pub add image_picker google_mlkit_text_recognition google_mlkit_document_scanner
flutter analyze && flutter test
```

Android needs `minSdkVersion` 21 or higher and a recent `compileSdkVersion`
(the document scanner plugin lists 36; check `android/app/build.gradle`). See `docs/adr/0003-phase-3-receipts.md`.

### Phase 3c (part 2): PDF import and sharing

New plugins: `flutter pub add pdfx file_picker pdf share_plus`. Import a PDF
from the scan screen (max 10 pages); share a document as PDF or images from
its screen.
