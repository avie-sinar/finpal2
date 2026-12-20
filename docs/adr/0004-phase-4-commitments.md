# ADR 0004: Phase 4, commitments

Status: in progress (4a verified, 4b delivered)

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
