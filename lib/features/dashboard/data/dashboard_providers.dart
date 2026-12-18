import 'package:finance_planner/core/dates/local_date.dart';
import 'package:finance_planner/features/dashboard/data/dashboard_repository.dart';
import 'package:finance_planner/features/dashboard/domain/dashboard_models.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The month the dashboard summarises.
final dashboardMonthProvider = Provider<DateTime>(
  (ref) => firstOfMonth(DateTime.now()),
);

final monthSummaryProvider = StreamProvider<MonthSummary>((ref) {
  final month = ref.watch(dashboardMonthProvider);
  return ref.watch(dashboardRepositoryProvider).watchMonthSummary(month);
});

final topExpenseCategoriesProvider = StreamProvider<List<CategorySpend>>((ref) {
  final month = ref.watch(dashboardMonthProvider);
  return ref
      .watch(dashboardRepositoryProvider)
      .watchTopExpenseCategories(month);
});
