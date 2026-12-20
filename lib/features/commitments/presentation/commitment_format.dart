import 'package:finance_planner/core/errors/result.dart';
import 'package:finance_planner/features/commitments/domain/recurrence.dart';
import 'package:finance_planner/features/commitments/domain/schedule_status.dart';
import 'package:material_ui/material_ui.dart';

/// "Monthly", "Every 2 weeks", "Every 3 months" and so on.
String describeRule(RecurrenceRule rule, CommitmentFrequency frequency) {
  if (frequency != CommitmentFrequency.custom) return frequency.label;
  final unit = switch (rule.unit) {
    RecurrenceUnit.oneTime => null,
    RecurrenceUnit.daily => 'day',
    RecurrenceUnit.weekly => 'week',
    RecurrenceUnit.monthly => 'month',
    RecurrenceUnit.yearly => 'year',
  };
  if (unit == null) return 'One time';
  return rule.interval == 1 ? 'Every $unit' : 'Every ${rule.interval} ${unit}s';
}

Color statusColor(BuildContext context, ScheduleStatus status) {
  final scheme = Theme.of(context).colorScheme;
  return switch (status) {
    ScheduleStatus.overdue => scheme.error,
    ScheduleStatus.dueToday => scheme.tertiary,
    ScheduleStatus.partial => scheme.tertiary,
    ScheduleStatus.paid => scheme.primary,
    ScheduleStatus.upcoming => scheme.onSurfaceVariant,
    ScheduleStatus.skipped => scheme.outline,
  };
}

IconData statusIcon(ScheduleStatus status) => switch (status) {
      ScheduleStatus.overdue => Icons.error_outline,
      ScheduleStatus.dueToday => Icons.today_outlined,
      ScheduleStatus.partial => Icons.timelapse_outlined,
      ScheduleStatus.paid => Icons.check_circle_outline,
      ScheduleStatus.upcoming => Icons.schedule_outlined,
      ScheduleStatus.skipped => Icons.skip_next_outlined,
    };

/// The failure message of a repository result, or null when it succeeded.
String? failureText(Result<Object?> result) =>
    result is Err<Object?> ? result.failure.message : null;
