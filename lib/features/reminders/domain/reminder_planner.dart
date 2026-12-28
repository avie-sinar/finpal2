import 'dart:convert';

import 'package:finance_planner/core/dates/local_date.dart';
import 'package:finance_planner/features/reminders/domain/reminder_models.dart';

/// A positive 31-bit id for [scheduleId] and [kind] (FNV-1a), the range the
/// notification plugins accept.
int reminderId(String scheduleId, NotificationKind kind) {
  var hash = 0x811c9dc5;
  for (final byte in utf8.encode('$scheduleId:${kind.dbName}')) {
    hash ^= byte;
    hash = (hash * 0x01000193) & 0xffffffff;
  }
  return hash & 0x7fffffff;
}

/// Works out which notifications to schedule. Pure: no clock, no plugin.
///
/// Operating systems cap pending notifications (iOS keeps 64), so only the
/// nearest [limit] are returned. The app plans again at every start and
/// after every change, so later ones are picked up as time passes.
class ReminderPlanner {
  const ReminderPlanner();

  static const int defaultLimit = 50;

  List<PlannedReminder> plan({
    required List<ReminderCandidate> candidates,
    List<DocumentDeadlineCandidate> documentDeadlines = const [],
    SavingsReminderInfo? savings,
    required ReminderSettings settings,
    required DateTime now,
    int limit = defaultLimit,
  }) {
    final planned = <PlannedReminder>[];
    for (final candidate in candidates) {
      if (!candidate.prefs.enabled) continue;
      final due = dateOnly(candidate.dueDate);

      final upcoming = settings.of(NotificationKind.commitmentUpcoming);
      final lead = candidate.prefs.leadDays ?? upcoming.leadDays;
      if (upcoming.enabled && lead > 0) {
        planned.add(
          _make(
            candidate,
            NotificationKind.commitmentUpcoming,
            _at(due, -lead, upcoming.time),
            lead == 1
                ? 'Due tomorrow, ${formatShortDate(due)}'
                : 'Due in $lead days, ${formatShortDate(due)}',
          ),
        );
      }

      final onDay = settings.of(NotificationKind.commitmentDue);
      if (onDay.enabled) {
        planned.add(
          _make(
            candidate,
            NotificationKind.commitmentDue,
            _at(due, 0, onDay.time),
            'Due today',
          ),
        );
      }

      final late = settings.of(NotificationKind.commitmentOverdue);
      if (late.enabled) {
        planned.add(
          _make(
            candidate,
            NotificationKind.commitmentOverdue,
            _at(due, 1, late.time),
            'Overdue since ${formatShortDate(due)}',
          ),
        );
      }
    }

    final expiry = settings.of(NotificationKind.documentExpiry);
    if (expiry.enabled) {
      for (final deadline in documentDeadlines) {
        final date = dateOnly(deadline.date);
        final lead = expiry.leadDays;
        final what = deadline.isWarranty ? 'Warranty ends' : 'Return by';
        final body = switch (lead) {
          0 => '$what today',
          1 => '$what tomorrow, ${formatShortDate(date)}',
          _ => '$what in $lead days, ${formatShortDate(date)}',
        };
        final key =
            '${deadline.documentId}:'
            '${deadline.isWarranty ? 'warranty' : 'return'}';
        planned.add(
          PlannedReminder(
            id: reminderId(key, NotificationKind.documentExpiry),
            at: _at(date, -lead, expiry.time),
            title: deadline.title,
            body: body,
            commitmentId: '',
            scheduleId: key,
            kind: NotificationKind.documentExpiry,
            payload: '$documentPayloadPrefix${deadline.documentId}',
          ),
        );
      }
    }

    final topup = settings.of(NotificationKind.savingsTopup);
    if (topup.enabled && savings != null && savings.openGoals > 0) {
      final day = topup.leadDays < 1
          ? 1
          : topup.leadDays > 28
          ? 28
          : topup.leadDays;
      final first = dateOnly(now);
      for (var offset = 0; offset < 3; offset++) {
        final date = DateTime(first.year, first.month + offset, day);
        final key = 'savings:${date.year}-${date.month}';
        planned.add(
          PlannedReminder(
            id: reminderId(key, NotificationKind.savingsTopup),
            at: _at(date, 0, topup.time),
            title: 'Savings goals',
            body: savings.openGoals == 1 && savings.onlyGoalName != null
                ? 'Time to add to ${savings.onlyGoalName}'
                : 'Time to add to your ${savings.openGoals} goals',
            commitmentId: '',
            scheduleId: key,
            kind: NotificationKind.savingsTopup,
            payload: savingsPayload,
          ),
        );
      }
    }

    final future =
        [
          for (final reminder in planned)
            if (reminder.at.isAfter(now)) reminder,
        ]..sort((a, b) {
          final byTime = a.at.compareTo(b.at);
          return byTime != 0 ? byTime : a.id.compareTo(b.id);
        });
    return future.length <= limit ? future : future.sublist(0, limit);
  }

  DateTime _at(DateTime due, int dayOffset, ReminderTime time) => DateTime(
    due.year,
    due.month,
    due.day + dayOffset,
    time.hour,
    time.minute,
  );

  PlannedReminder _make(
    ReminderCandidate candidate,
    NotificationKind kind,
    DateTime at,
    String body,
  ) => PlannedReminder(
    id: reminderId(candidate.scheduleId, kind),
    at: at,
    title: candidate.commitmentName,
    body: body,
    commitmentId: candidate.commitmentId,
    scheduleId: candidate.scheduleId,
    kind: kind,
  );
}
