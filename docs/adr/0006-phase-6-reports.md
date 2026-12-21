# ADR 0006: Phase 6, reports and export

## Decisions (agreed 2026-12-21)

* **Reports:** spending by category, income against expense over time, and
  month-to-month comparison. Account balance history is left out for now.
* **Export:** a CSV of transactions and a PDF summary report, both handed to
  the phone's share sheet (share_plus). Nothing is uploaded anywhere.
* **Rules:** transfers are never reported; only income and expense count.
  Everything is in the default currency, using each transaction's stored base
  amount, exactly as budgets do.

## Rules in the calculations

* A subcategory is reported under its parent.
* The spending breakdown shows the six biggest categories and folds the rest
  into one "Other" slice; uncategorised spending is its own slice. Shares are
  basis points, rounded down, so they may add to slightly under 100%.
* The trend always has a point for every month in the range, zero when empty.
* A comparison percentage is null when the earlier month had no spending.
* CSV: CRLF line ends, amounts as plain decimals with a dot, dates as
  `YYYY-MM-DD`. Text cells that begin with `=`, `+`, `-`, `@`, tab or carriage
  return get a leading apostrophe so a spreadsheet never runs them as a
  formula; numbers and dates are never altered.

## Delivery

* 6a: pure calculations and the CSV builder with tests (no UI, no packages).
* 6b: report queries and the export service (CSV file, PDF) with tests.
* 6c: report screens with fl_chart and the export actions.

## 6b notes

* `ReportRepository` reads the numbers (spending by category, trend,
  month comparison, summary, export rows). Reports count income and expense
  only; the CSV also lists transfers (with the To account column), because a
  file of your own records should not silently leave rows out.
* A subcategory is written `Parent / Child` in the CSV. Deleted categories
  keep their names on reports and in the file.
* The CSV starts with a UTF-8 byte-order mark so spreadsheets read non-English
  text correctly. Files are made in a temporary folder, named
  `Transactions YYYY-MM-DD to YYYY-MM-DD.csv` / `Summary YYYY-MM.pdf`, and
  removed after sharing. Nothing is uploaded.
* The PDF uses the standard PDF fonts, so characters outside Latin scripts in
  a category name may not draw. Embedding a font is a later improvement.
* The PDF's drawn content is not asserted in tests (the file is compressed);
  check it by eye once the export button exists in 6c.

## 6c notes

* More > Reports is one screen with a month switcher: totals, spending by
  category (ring plus a legend with amounts and shares), the last 6 months
  (bars plus a list of exact amounts), and the comparison with the month
  before. Charts are for shape only; every number is also written out, so
  nothing depends on reading a chart.
* Export (selected month or year) shares via the system share sheet and
  removes the temporary file afterwards. A CSV with no rows is not shared.
* Drill-down: tapping a category row opens Transactions filtered to that
  month's expenses in the category and its direct subcategories (the same
  rule the report uses). The uncategorised row opens transactions with no
  category. The "Other" row stands for several categories and is not
  tappable. The list shows a "Showing <category>" line with a Clear button;
  Clear removes the category scope and keeps the period and type.
* Not built: a custom date range (month and year only).
* Needs `flutter pub add fl_chart`.
