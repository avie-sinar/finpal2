# ADR 0005: Phase 5, budgets and the monthly planner

## Decisions (agreed 2026-12-20)

* **Recurring limits with per-month overrides.** One recurring budget
  (`budgets.month IS NULL`) holds a limit per category that applies every
  month. A month may have its own budget row (`month = 'YYYY-MM'`) whose
  limits replace the recurring ones category by category, and may add
  categories the recurring budget lacks.
* **No rollover.** Each month stands alone.
* **The planner includes commitments automatically.** A month's plan lists
  unpaid commitment due dates from the schedule, plus the user's own planned
  expenses. Left = income - commitments - planned - savings and investment
  targets. A negative result is shown as "over planned".

## Rules

* Budgets and the plan work in the default currency, using the stored
  `base_amount_minor` of each transaction. Commitment rows in another
  currency are listed but not added (no rate exists for a future date).
* A budget on a category also counts its direct subcategories. When a parent
  and its child are both budgeted, the child's spending appears in both lines
  but is counted once in the month totals.
* "Near the limit" starts at 80 percent of the limit; "over" is strictly
  above it. A zero limit has no percentage and any spending is over.
* Only expenses count; transfers and income never do.
* Paid commitments are not in the plan's commitment total: their money is
  already in the actuals, and counting them twice would double it.
* Planned figures are stored; actuals are always computed from transactions.

## Delivery

* 5a: pure budget and plan arithmetic with tests (no UI, no schema change).
* 5b: repositories (budgets, plans, month spending) and providers.
* 5c: budget screens and editor, planner screen, dashboard budget card.
* 5d: budget notifications (near limit, exceeded) using the Phase 4d
  scheduler.

## 5b notes

* No schema change. The recurring budget is the `budgets` row with
  `month IS NULL`; a month's own limits live in a row with `month = 'YYYY-MM'`.
  Both rows are created on first use. Removing a month limit soft-deletes it,
  which returns the category to its recurring limit.
* Budgets accept expense and commitment categories (commitment payments are
  expenses), never income categories.
* `PlanRepository.getMonth` returns the figures, the month's unpaid
  commitment due dates, the summary, the actuals and the plan-versus-actual
  comparison in one value, so the screen has a single source.
* "Paid commitments" for a month are the base-currency values of the
  expenses created by payments against due dates in that month.
* `copyMonth` starts a month from another and refuses when the target month
  already has a plan, so it never overwrites.
