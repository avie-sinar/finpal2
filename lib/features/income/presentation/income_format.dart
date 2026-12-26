import 'package:finance_planner/features/income/domain/income_models.dart';
import 'package:material_ui/material_ui.dart';

/// Where an expected receipt stands today.
enum IncomeStatus { received, skipped, overdue, dueToday, upcoming }

extension IncomeStatusText on IncomeStatus {
  String get label => switch (this) {
    IncomeStatus.received => 'Received',
    IncomeStatus.skipped => 'Skipped',
    IncomeStatus.overdue => 'Expected, not received yet',
    IncomeStatus.dueToday => 'Expected today',
    IncomeStatus.upcoming => 'Upcoming',
  };

  bool get isOpen =>
      this == IncomeStatus.overdue ||
      this == IncomeStatus.dueToday ||
      this == IncomeStatus.upcoming;

  IconData get icon => switch (this) {
    IncomeStatus.received => Icons.check_circle_outline,
    IncomeStatus.skipped => Icons.skip_next_outlined,
    IncomeStatus.overdue => Icons.hourglass_bottom_outlined,
    IncomeStatus.dueToday => Icons.today_outlined,
    IncomeStatus.upcoming => Icons.schedule_outlined,
  };

  Color color(ColorScheme scheme) => switch (this) {
    IncomeStatus.received => scheme.primary,
    IncomeStatus.skipped => scheme.outline,
    IncomeStatus.overdue => scheme.tertiary,
    IncomeStatus.dueToday => scheme.tertiary,
    IncomeStatus.upcoming => scheme.onSurfaceVariant,
  };
}

IncomeStatus incomeStatus(IncomeDue due, DateTime today) {
  if (due.received) return IncomeStatus.received;
  if (due.skipped) return IncomeStatus.skipped;
  if (due.dueDate.isBefore(today)) return IncomeStatus.overdue;
  if (due.dueDate == today) return IncomeStatus.dueToday;
  return IncomeStatus.upcoming;
}
