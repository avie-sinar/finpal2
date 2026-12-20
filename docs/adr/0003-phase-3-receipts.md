# ADR 0003: Phase 3, receipts and documents

Status: 3a verified locally (analyze clean, 215 tests pass). 3b implemented,
awaiting local `flutter analyze` and `flutter test`. 3c not started.

## Delivery plan

| Step | Scope | State |
| --- | --- | --- |
| 3a | Pure-Dart receipt parser, fixtures, accuracy tool | Verified |
| 3b | File store, documents repository, duplicate detection, library UI | Delivered, unverified |
| 3c | Capture and import, ML Kit OCR, review screen, export and share | After 3b |

## 3a: the receipt parser

Location: `lib/features/documents/domain/receipt_parser/`. No Flutter, Drift or
platform imports, so it runs under plain `dart` and is unit tested without a
device.

* Input: OCR text as lines, one list per page. Output: `ParsedReceipt`, where
  every field is a `ParsedField` (value plus confidence) or `null`.
* A field the parser is unsure about is `null`, never a guess. The review
  screen (3c) shows blank fields for the user to fill in.
* Money is read only with exactly two decimals, so quantities, phone numbers
  and percentages are not taken as amounts. Output is in minor units.
* Dates are read day-first. Dates before 2000 or more than a day in the future
  are rejected, and lines marked due, expiry or similar are skipped.
* Total: last strong label (GRAND TOTAL, AMOUNT DUE, JUMLAH BESAR ...), else
  last plain TOTAL, else cash minus change at lower confidence. Rounding sign
  is derived from the earlier total, not trusted from the printed sign alone.
  When subtotal, tax, service charge and rounding add up to the total the
  confidence rises; when they do not, a warning is added.
* Multi-page documents are merged in page order; the last total wins.
* Line items are the least reliable part. They carry lower confidence
  (0.8 when quantity x unit price matches the line total, 0.4 when not, 0.5
  for a single amount) and the review screen must present them as suggestions.

### Accuracy, honestly

The 12 fixtures in `test/fixtures/receipts/` are SYNTHETIC: invented merchants
in typical Malaysian layouts (grocery with SST, restaurant with service
charge, petrol, pharmacy, Malay-language, utility bill, e-wallet slip, GST era,
two pages). They were written alongside the parser, so passing them proves
regression safety, not real-world accuracy.

The Phase 3 exit criterion (a fixture-corpus accuracy report) is therefore
only met once real OCR text is added. To do that:

1. Run ML Kit (or any OCR) on 10 to 20 receipts and save the text as
   `NAME.txt`. Separate pages with a line `===PAGE===`. Remove names,
   addresses, card numbers and phone numbers first.
2. Optionally add `NAME.expected.json` with hand-checked values (keys:
   `merchant`, `date`, `documentNumber`, `subtotal`, `tax`, `serviceCharge`,
   `rounding`, `total`, `paymentMethod`, `kind`, `items`; money in minor
   units, items as `[name, qtyMilli, unit, discount, total]`).
3. `dart run tool/receipt_accuracy.dart <folder> [--show]`

The report separates **wrong** (parser produced a different value, the risky
case) from **missing** (parser stayed blank, the safe case).

### Privacy

The tool and tests run locally and send nothing anywhere. The parser never
logs document content.

## Deviations and open points

* Rule-based on purpose (per the approved proposal); no ML model beyond
  on-device OCR.
* Only MYR-style amounts (comma thousands, dot decimals; a comma decimal is
  also tolerated). Currencies with 0 or 3 decimals are not parsed in 3a.
* Item extraction is expected to need tuning once real receipts are available.

## 3b: file store, documents and library

No schema change: `app_files`, `documents`, `document_pages` and
`transaction_documents` already existed. New packages: `crypto` (SHA-256),
`path`, `path_provider` (app directory).

* `FileStore` (`data/file_store.dart`): files live under one app-private root,
  `tmp/` for staging and `files/YYYY/MM/<id>.<ext>` once committed. Records
  hold only the relative path; `resolve` rejects absolute paths, `..`, empty
  segments and backslashes. Committed files are never rewritten.
* Save order (`DocumentRepository.create`): stage and hash, then ONE database
  transaction for the document, its `app_files` and pages (and the optional
  transaction link), then move files into place. If the move fails, the rows
  and any moved files are removed again, so nothing is left half-saved.
* `documents.content_hash` is the file's SHA-256 for a single page, otherwise
  the SHA-256 of the page hashes joined by commas in page order.
* Duplicate detection (`findDuplicates`) reports same file, same document
  number from the same merchant, and same merchant, date and total
  (case-insensitive, trimmed). It only reports; the caller asks the user and
  never blocks a save.
* Delete is a soft delete of the document, its pages and its links. The
  transaction is never touched, the files stay, and `restore` brings back
  exactly what the delete removed (matched by deletion timestamp), which
  backs the Undo snackbar.
* `reconcileFiles` removes stale staging files and unreferenced files (after a
  one-hour grace period so an in-progress save is safe) and reports registered
  files missing from disk. It does not delete records, because the user may
  be able to restore the file. It is NOT yet called at startup; 3c wires it.
* Library UI: Documents tab lists documents with search (merchant, number,
  notes) and kind filter, opens a detail screen (fields, pages, attached
  transactions), edit sheet, delete with undo.

### Limits of 3b

* There is no way to add a document from the app yet; capture and import are
  3c. The library therefore shows an empty state until then. Tests create
  documents through the repository.
* Page images are not previewed yet (3c adds the viewer and thumbnails).

## Schema 2: keeping original page files

Decision (confirmed): a cropped or rotated page keeps its untouched original
through a new nullable column `document_pages.original_file_id`. `file_id` is
always the file shown; `original_file_id` is set only when that file is an
edited copy (null means the shown file is itself the original).

* Migration 1 -> 2 is raw SQL (`ALTER TABLE ... ADD COLUMN ... REFERENCES
  app_files (id) ON DELETE RESTRICT`). Raw SQL so the step keeps its meaning
  when later versions change the same table. A column-level constraint is
  used because SQLite cannot add a table-level foreign key with ALTER TABLE.
* `migrationSteps` entries now receive the database as well as the migrator.
* `documents.content_hash` is computed from the originals, so cropping a
  photo does not hide that it is the same photo.
* `DocumentRepository.create` takes `originals:` (same length as the pages,
  null where a page is its own original). `DocumentPageInfo.isEdited` and
  `originalPath` expose it.
* Tests: `test/core/database/migration_test.dart` opens a database at version
  1 and runs the real upgrade path, checks existing rows survive and that the
  new column is an enforced foreign key; a fresh database is checked for the
  same shape.
* Generated code changed: run `dart run build_runner build
  --delete-conflicting-outputs` after unzipping.

## 3c, first half: capture, OCR and review

New packages: `image_picker`, `google_mlkit_text_recognition`,
`google_mlkit_document_scanner`. No schema change.

* **Capture** (`capture_service.dart`): ML Kit document scanner (edge
  detection and crop, Android), plain camera, or gallery with several images
  for a multi-page receipt. Behind an interface so it can be faked in tests.
* **OCR** (`text_recognizer.dart`): ML Kit Latin script, on device. Nothing is
  uploaded. ML Kit returns a receipt's label column and amount column as
  separate blocks, so `mergeIntoRows` (pure Dart, tested) rejoins lines that
  share a visual row before the parser sees them.
* **Pipeline** (`scan_pipeline.dart`): stage each image, read it, parse, build
  a draft. An unreadable page does not stop the others; if nothing can be
  read the draft is blank (status `failed`) and the user can still file the
  document by hand.
* **Review screen**: shows the page images, every field, and the items.
  Fields the parser left empty or was unsure about (below 0.7) say "Please
  check"; items are always labelled suggestions. Nothing is saved until the
  user taps Save. Leaving asks for confirmation and discards the staged files.
* **Saving** (`ReceiptSaveService`): creates the expense first, then the
  document linked to it; if the document fails the expense is deleted again,
  and the staged files are kept so the user can retry. Items define the
  expense total only when they add up exactly to the printed total (with the
  rounding line); otherwise the printed total is used and the items are kept
  as detail.
* **Duplicates**: checked before saving (same file, same number, same
  merchant/date/total). The user is asked; saving is never blocked.
* **Startup**: `reconcileFiles` now runs in the background at start and can
  never delay or fail startup. Missing files are detected but not yet shown.
* **Foreign currency**: choosing an account in another currency shows the
  exchange-rate field, prefilled from the latest rate used for that currency.

### Phase 3c, second half: PDF import and sharing

* **PDF import**: a PDF is always rasterised (pdfx, long side about 2200 px,
  at most 10 pages) and read by the same OCR path as photos. The text layer is
  not used, so scanned and digital PDFs behave the same. The PDF is stored as
  the untouched original (`original_file_id`) shared by all its pages; the PNG
  pages are what the app shows.
* **Duplicate hash**: computed from the originals, de-duplicated, so
  re-importing the same PDF is detected as the same file.
* **Sharing**: from the document screen, as a PDF (one A4 page per image;
  JPEG/PNG only) or as images. Copies are made in a temporary folder with safe
  names (letters, digits, spaces, `. _ -`) and deleted after sharing; the
  app's private files are never handed out.
* **Document screen**: page thumbnails, full-screen zoomable view, and an
  "Edited (original kept)" note.

### Not in this delivery

* No in-app crop or rotate: the document scanner crops. Camera and gallery
  images are stored as they are, so `original_file_id` is not used yet.
* The review screen and capture screens have no widget tests; they depend on
  plugins that need a device.
* Real-world OCR accuracy is unmeasured until real receipt text is available.
