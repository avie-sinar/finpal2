import 'package:finance_planner/features/reports/domain/report_calculator.dart';
import 'package:finance_planner/features/reports/domain/report_models.dart';
import 'package:finance_planner/features/transactions/domain/ledger_transaction.dart';
import 'package:finance_planner/features/transactions/domain/transaction_filter.dart';

/// The category and its direct subcategories: the transactions a report
/// slice for that category adds up.
Set<String> categoryAndChildren(String id, Map<String, String?> parentOf) => {
      id,
      for (final entry in parentOf.entries)
        if (entry.value == id) entry.key,
    };

/// The transaction list behind a spending slice: the same expenses, in the
/// same period. Null for the "Other" slice, which stands for several
/// categories and has no single list to open.
TransactionFilter? drillDownFilter(SpendSlice slice, SpendingReport report) {
  if (slice.kind == SliceKind.other) return null;
  final lastDay = DateTime(
    report.toExclusive.year,
    report.toExclusive.month,
    report.toExclusive.day - 1,
  );
  final id = slice.categoryId;
  return TransactionFilter(
    type: TxType.expense,
    from: report.from,
    to: lastDay,
    categoryIds:
        id == null ? const {} : categoryAndChildren(id, report.parentOf),
    uncategorisedOnly: id == null,
    scopeLabel: id == null
        ? 'uncategorised spending'
        : report.labels[id]?.name ?? 'this category',
  );
}
