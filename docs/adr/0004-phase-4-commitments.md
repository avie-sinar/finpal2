# ADR 0004: Phase 4, commitments

Status: in progress (4a-4c verified; 4d part 1 delivered)

## Delivery plan

* **4a** Pure domain: recurrence expansion and derived status. No storage.
* **4b** Repository: create/edit/end commitments, schedule generation, mark
  paid (one DB transaction, one expense), partial payments, skip, undo.
* **4c** Screens: list grouped by status, detail with schedule, add/edit form,
  pay sheet, dashboard "due soon".
* **4d** Reminders: flutter_local_notifications, rolling window, permissions.

## 4a decisions

* A rule is "every N units" over `one_time | daily | weekly | monthly |
  yearly`. Quarterly, half-yearly and biweekly are intervals, not new units.
* A monthly or yearly day that does not exist in a month becomes that month's
  last day; the original day is kept for later months (31 Jan, 28 Feb, 31 Mar).
* `occurrenceCount` counts from the start date, so looking at a later window
  cannot restart an ended series.
* Schedule rows are generated for a rolling 12 months and capped by the
  commitment's end date. `missingScheduleDates` returns only dates that have
  no row yet, so generation is idempotent.
* Status is derived: skipped, then paid (payments >= expected), then partial,
  then by date (overdue, due today, upcoming). A late partial payment shows as
  partly paid, with the amount still outstanding. An overpayment is not
  carried to the next due date.
* A row expecting 0 counts as paid; the form should require a positive
  amount for commitments (to be enforced in 4b/4c).

## 4b decisions

* **Pay** is one database transaction: the expense (through
  `TransactionRepository.create`, so all its rules apply) plus the payment
  row. If either fails, neither is kept. The expense uses the commitment's
  name, category and payment method, the chosen account, and the amount as
  entered (an overpayment is allowed; it is not carried forward).
* **Double submit**: a second payment with the same schedule row, amount and
  date is refused as already recorded. A fully paid row refuses more payments.
* **Currency**: a commitment's currency is its account's (or the default
  currency without an account). Paying needs an account in that currency;
  foreign-currency commitments with exchange rates are not supported yet.
* **Undo payment** soft-deletes the payment and its expense together. The
  expense cannot be deleted on its own while a live payment points at it.
* **Edit** changes only rows due today or later with no payment and not
  skipped: they get the new amount, or are removed if the new rule no longer
  produces that date. Past, paid, part-paid and skipped rows are never
  rewritten, and editing never creates past rows. A new commitment whose start
  date is in the past does create those rows, as overdue, so history can be
  recorded or skipped.
* **Delete** soft-deletes the commitment, its rows and its payment links; the
  expenses stay as ordinary transactions. Restore brings back exactly what
  that delete removed (matched by deletion time).
* **Schedule window**: `extendSchedules(today)` adds missing rows for active
  commitments; it will run at app start (wired in 4c).
* A skipped row, or one with payments, cannot be moved or have its amount
  changed; a due date cannot move onto a date that already has a row.

## 4c decisions

* **Commitments tab**: grouped into Overdue, Due today, Coming up, Nothing
  left to pay, and Paused, ordered by next unpaid due date. The next due date
  is the earliest row that is not skipped and not fully paid, so a part-paid
  row keeps the commitment in "Overdue" until the rest is paid.
* **Detail screen**: "To pay" and "History" lists (first 6, then show all).
  Tapping a row offers record payment, skip/restore, move date, change the
  amount for that date (hidden once a payment exists), and undo for each
  payment. Pause/resume, edit and delete (with Undo) are in the app bar.
* **Pay sheet**: amount starts at what is still outstanding; changing it
  records a part payment. Accounts offered are those in the commitment's
  currency. Failures from the repository are shown as written there.
* **Form**: presets plus a custom "every N days/weeks/months/years"; ends
  never, on a date, or after N payments. The first due date also sets the
  day of the month. Editing explains that only future unpaid dates change.
* **Startup**: `extendSchedules` runs in the background at app start
  (failures are ignored; it runs again next start).
* Not in 4c: dashboard "due soon" card, reminders (4d), documents linked to a
  commitment.

## 4d part 1: reminder planning (no plugin yet)

* `ReminderPlanner` is pure: given the unpaid due dates, the settings and
  "now", it returns the notifications to schedule. Three kinds, each with its
  own switch and time (default 09:00): N days before (default 3), on the due
  date, and the day after (overdue). Per commitment, `reminder_json` can mute
  it or set its own "days before"; no value means the defaults.
* Only future times are returned, sorted, and capped at the nearest 50 (iOS
  keeps 64 pending). The app plans again at every start and after every
  change, so later reminders are picked up as time passes.
* Notification text has the commitment name and a date only. Amounts never
  appear, because notifications can show on a locked screen.
* Ids are a stable hash of schedule row and kind, so replanning replaces
  rather than duplicates.
* Reminders are planned only for active commitments' rows that are not skipped
  and not fully paid, so paying or skipping a date removes its reminders at
  the next plan.
* Times are local wall-clock; the scheduler (part 2) pairs them with the
  device time zone.

## 4d part 2: scheduling and settings

* `ReminderScheduler` is a small interface; `LocalNotificationScheduler`
  wraps `flutter_local_notifications`. `ReminderService` is the only caller
  and is tested with a fake scheduler.
* Android reminders use **inexact** alarms. A bill reminder a few minutes
  late is harmless, and this avoids the exact-alarm permission.
* Times reach the plugin as absolute UTC instants, so no time-zone database
  or `flutter_timezone` is needed. A change of device time zone is picked up
  at the next plan (every app start and every change).
* The plan runs at startup and, debounced by one second, whenever commitments
  or reminder settings change. Overlapping runs are merged; the last state
  wins. Failures in the plugin are swallowed so notifications can never
  break the ledger.
* Each plan replaces the pending set: ids no longer wanted are cancelled.
* Permission is requested after the first commitment with reminders on is
  saved, or from Settings > Reminders. Refusal leaves the app fully usable.
* Tapping a notification opens that commitment; so does launching from one.
* Plugin behaviour (permission prompt, delivery, tap, reboot) can only be
  verified on a real device; see `docs/android-notifications.md`.

## 4e: dashboard card, document links, missing-file check

* The dashboard shows "Due soon": unpaid due dates that are overdue or fall
  within 14 days (at most 5, oldest first). Skipped, fully paid, paused and
  deleted rows are left out; a part-paid row shows what is still to pay.
  The card is hidden when there is nothing to show.
* Documents attach to a commitment through the existing
  `commitment_documents` link table (no schema change). Attaching twice is a
  no-op; detaching and deleting never remove the other side.
* Settings > Check stored files lists pages whose image, thumbnail or
  pre-edit original is no longer on the device. The check is read-only; the
  user can open the document to delete it or restore a backup. It is separate
  from the startup `reconcileFiles`, which cleans up and does not report.
