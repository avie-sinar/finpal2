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

## 5c notes

* More > Budgets and More > Planner (also reachable from the Planner's app bar).
  Budgets: month switcher, summary, one card per category with progress,
  status and remaining; tapping a line edits it. A limit is saved either for
  every month or for the shown month only; saving "every month" while the
  month has its own limit replaces that limit too, so the screen shows what
  was typed.
* Planner: left to spend, income and targets (one editor), unpaid
  commitments for the month (tap to open), planned expenses, and plan against
  actual in words ("Spending is under plan by ...").
* An empty month offers "Copy last month's plan"; it never overwrites.
* The dashboard shows a Budgets card for the current month when budgets
  exist: left or over, and how many lines are near or over their limit.

## 5d: budget alerts

* Two new notification kinds, `budget_near_limit` and `budget_exceeded`, both
  on by default and switchable in Settings > Reminders. They have no time:
  an alert is shown when spending crosses a line.
* Alerts are raised **while the app is running**, about a second after the
  change that crossed the line (and once at start). Nothing is scheduled in
  the background, because spending only changes when the user changes data in
  the app. Closing the app between a transaction and the check cannot lose an
  alert: the next start checks again.
* Each category gets at most one "near" (80%) and one "over" alert per month.
  The level already shown is stored in `application_preferences` under
  `budget_alert:YYYY-MM:<categoryId>`. Raising a limit afterwards does not
  bring an alert back for the same month.
* Without notification permission nothing is shown and nothing is marked as
  sent, so the alert is raised once permission is given.
* The text is the category name and the level, never an amount. Tapping the
  notification opens the budgets (payload `budgets`; commitment notifications
  still carry the commitment id).
* The plan-ahead reminder scheduler is unchanged apart from a `showNow`
  method on its interface and a second Android channel, `budget_alerts`.
