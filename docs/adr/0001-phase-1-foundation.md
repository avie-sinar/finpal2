# ADR 0001: Phase 1 foundation decisions

Status: accepted (architecture proposal approved 2026-12-16)

## Decisions

1. **Feature-first Clean Architecture.** `core/` holds shared code; each
   feature will have `domain`, `data` and `presentation`. Phase 1 contains no
   feature logic yet, so only `settings` and `more` have presentation code.
2. **Riverpod without code generation.** Plain `Provider` and `Notifier`.
   This avoids a second generator beside Drift's. Revisit if provider count
   makes boilerplate painful.
3. **Money is integer minor units.** `Money` carries a currency code. Rounding
   is half away from zero and lives in `money_math.dart`. No `double` appears
   in `core/money`.
4. **Multi-currency per transaction.** Each transaction stores its own
   currency, a user-entered rate in millionths and a base amount in the
   default currency. No live rates are fetched.
5. **Every synced table** has a UUID v7 `id`, `created_at`, `updated_at`,
   `deleted_at` and `rev`. Uniqueness that must survive soft deletion uses
   partial indexes in `custom_indexes.dart`.
6. **Status of a commitment payment is derived**, not stored; only `skipped`
   is stored on a schedule row.
7. **Appearance** is one JSON object in `SharedPreferences`, read before the
   first frame. Colour schemes come from `ColorScheme.fromSeed`, which keeps
   text colours accessible for any seed; tests check this for every preset
   and several extreme custom colours.
8. **Placeholder screens** for later phases say "Coming in Phase N" on screen.
   They are not presented as working features.

## Deviations from the approved proposal

| Proposal | Phase 1 | Reason |
| --- | --- | --- |
| Amount columns named `*_sen` | Named `*_minor` | Transactions can now be in any currency, so "sen" would be wrong. |
| 24 tables including `loans` | 23 tables; `loans` omitted | The loans feature is deferred; its table arrives with a migration when needed. |
| `transactions.commitment_payment_id` | Link kept only in `commitment_payments.transaction_id` | One direction avoids a circular foreign key and insert-order problems. The reverse lookup is a query. |
| Five tabs plus a "More" tab | Five destinations: Dashboard, Transactions, Documents, Commitments, More | Material guidance allows at most five. Planner, Reports, Categories and Settings sit under More. |
| `very_good_analysis` lints | `flutter_lints` plus a few extra rules | Fewer unverified warnings while the project could not be analysed. Can be tightened later. |
| FTS5 search index in schema | Deferred to Phase 2 | Global search is built with the transactions feature. |
| Appearance mirrored into `application_preferences` | `SharedPreferences` only | The mirror is needed for backup and sync; it is added in Phase 7. |
| `riverpod_annotation` | Not used | See decision 2. |

## Verification status

Phase 1 was written without a Flutter SDK or network access to pub.dev, so
`flutter pub get`, `build_runner`, `flutter analyze` and `flutter test` have
**not** been run. See the README for the commands.

## Foreign keys are declared as table constraints

Drift's `.references()` produced no `REFERENCES` clauses in the generated SQL
in this project (checked with `grep REFERENCES app_database.g.dart`), so
SQLite never enforced RESTRICT/CASCADE. Every foreign key is therefore also
declared in the table's `customConstraints` as `FOREIGN KEY (...) REFERENCES
... ON DELETE ...`. `.references()` stays for Drift's own relation metadata.
The database tests cover RESTRICT and CASCADE behaviour.
