# ADR 0002: Phase 2, core finance

Status: implemented, awaiting local `flutter analyze` and `flutter test`.

## What Phase 2 delivers

* First-run data: a profile (default currency MYR), a Cash account and 26
  default categories. It runs once and is recorded in
  `application_preferences` (`seed.v1`). A default category the user deletes
  is not brought back.
* Categories: expense, income and commitment kinds, one level of
  subcategories, built-in icon and colour choices. A category that anything
  uses cannot be deleted.
* Accounts: five types, one currency each, an opening balance, archive and
  delete. Balances are computed from transactions and never stored.
* Transactions: income, expense and transfer, with optional line items, a
  typed or item-based total, receipt rounding (including the Malaysian
  5-sen helper), payment method, notes, edit, delete with undo.
* Search and filters: by text, type, category, account and date range.
* A minimal dashboard: this month's income and spending, top spending
  categories, account balances and the latest transactions.

No database tables or columns changed, so there is no migration and no
`build_runner` run is needed.

## Decisions

1. **The currency belongs to the account.** A transaction is always in its
   account's currency. To record a transaction in another currency, use an
   account in that currency. The user approved "different transactions with
   different currencies"; this is the reading that keeps balances
   correct. The alternative (any currency on any account) needs a second
   amount per transaction for the account's own currency.
2. **Transfers must stay within one currency.** A cross-currency transfer
   needs both amounts and is not supported yet. The form only offers
   destination accounts in the same currency, and the repository rejects the
   rest.
3. **One main currency, from the profile** (MYR). Every transaction stores
   its own exchange rate and base amount, so rates that change over time never
   need recomputing.

   When a new transaction is in a foreign currency, the rate field starts at
   the rate of the latest transaction (by date) in that currency. The user can
   always overwrite it; a typed rate is never replaced.

## Deviations from the architecture proposal

* **Search uses SQL `LIKE`, not FTS5.** It searches title, notes, category
  name and item names, with `%` and `_` in the user's text matched literally.
  FTS5 depends on the SQLite build on each platform and could not be checked
  from the build environment. For one person's data, `LIKE` is fast enough.
  FTS5 can replace it later without changing the screens.
* **Category logos are not available yet.** Categories use built-in icons.
  The `icon_file_id` column is ready, but picking an image needs the file
  storage that arrives with Phase 3.

## Behaviour worth knowing

* **Exchange rates.** The user types "1 USD = 4.45 MYR". The database stores
  a minor-unit-to-minor-unit rate in millionths, so currencies with no
  decimals (JPY, KRW) convert correctly. Rates are always typed by the user.
* **Soft delete.** Deleting a transaction, account or category sets
  `deleted_at`; the row stays so a future sync can propagate the deletion and
  undo works. There is no trash screen yet. Deleting an account is allowed
  only when it has no live transactions; otherwise it is archived.
* **A transaction needs an account.** The column allows null for later
  features, but the form and repository require one so balances are complete.
* **Item categories.** An item may have its own category. Dashboard category
  totals still use the transaction's category; item-level splits arrive with
  the reports in Phase 6.
* **Transfers are not income or spending.** Dashboard totals leave them out.
* Everything in this phase imports `package:material_ui`, matching the
  migration done in Phase 1.

## Tests

Repository tests run against an in-memory SQLite database with foreign keys
on: seeding, categories, accounts and balances, transactions (items,
reconciliation on edit, validation, search, filters, delete and restore) and
dashboard totals. The amount rules, exchange rates, quantities and dates have
plain unit tests. The widget smoke test replaces the data streams with fixed
values, because a real database cannot be driven inside `FakeAsync`.
