import 'dart:async';

import 'package:finance_planner/core/dates/local_date.dart';
import 'package:finance_planner/features/commitments/data/commitment_providers.dart';
import 'package:finance_planner/features/commitments/data/commitment_repository.dart';
import 'package:finance_planner/features/documents/data/document_providers.dart';
import 'package:finance_planner/features/documents/data/document_repository.dart';
import 'package:finance_planner/features/reminders/data/notification_settings_repository.dart';
import 'package:finance_planner/features/reminders/data/reminder_scheduler.dart';
import 'package:finance_planner/features/reminders/domain/reminder_models.dart';
import 'package:finance_planner/features/reminders/domain/reminder_planner.dart';
import 'package:finance_planner/features/savings/data/savings_repository.dart';
import 'package:finance_planner/features/savings/domain/savings_models.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Plans reminders from the database and hands them to the scheduler.
///
/// Planning never throws: a failure here must not break saving a commitment
/// or opening the app, and the next plan (at the next change or start)
/// corrects it.
class ReminderService {
  ReminderService({
    required NotificationSettingsRepository settings,
    required CommitmentRepository commitments,
    required ReminderScheduler scheduler,
    DocumentRepository? documents,
    SavingsRepository? savings,
    DateTime Function()? clock,
  }) : _settings = settings,
       _savings = savings,
       _commitments = commitments,
       _documents = documents,
       _scheduler = scheduler,
       _clock = clock ?? DateTime.now;

  /// How far ahead due dates are considered. The planner then keeps only the
  /// nearest reminders, so this just bounds the query.
  static const int lookAheadDays = 120;

  final NotificationSettingsRepository _settings;
  final CommitmentRepository _commitments;
  final ReminderScheduler _scheduler;
  final DocumentRepository? _documents;
  final SavingsRepository? _savings;
  final DateTime Function() _clock;

  Future<void>? _running;
  bool _again = false;

  /// Plans now. Calls that arrive while a plan is running are merged into one
  /// follow-up plan, so the last change always wins and plans never overlap.
  Future<void> replan() {
    final running = _running;
    if (running != null) {
      _again = true;
      return running;
    }
    return _running = _loop();
  }

  Future<void> _loop() async {
    try {
      do {
        _again = false;
        await _planOnce();
      } while (_again);
    } finally {
      _running = null;
    }
  }

  Future<void> _planOnce() async {
    try {
      final now = _clock();
      final today = dateOnly(now);
      final settings = await _settings.get();
      final candidates = await _commitments.reminderCandidates(
        from: DateTime(today.year, today.month, today.day - 1),
        to: DateTime(today.year, today.month, today.day + lookAheadDays),
      );
      final deadlines = await _documents?.deadlineCandidates(
        from: today,
        to: DateTime(
          today.year,
          today.month,
          today.day + lookAheadDays + CommitmentReminderPrefs.maxLeadDays,
        ),
      );
      final goals = await _savings?.watchGoals().first;
      final open = [
        for (final goal in goals ?? const <GoalSummary>[])
          if (!goal.isReached) goal,
      ];
      final planned = const ReminderPlanner().plan(
        candidates: candidates,
        documentDeadlines: deadlines ?? const [],
        savings: SavingsReminderInfo(
          openGoals: open.length,
          onlyGoalName: open.length == 1 ? open.first.name : null,
        ),
        settings: settings,
        now: now,
      );
      await _scheduler.replaceAll(planned);
    } on Object {
      // Intentionally quiet; see the class comment.
    }
  }

  /// Asks for notification permission if it is not already given.
  Future<bool> ensurePermission() async {
    try {
      if (await _scheduler.notificationsAllowed()) return true;
      return await _scheduler.requestPermission();
    } on Object {
      return false;
    }
  }
}

final reminderServiceProvider = Provider<ReminderService>(
  (ref) => ReminderService(
    settings: ref.watch(notificationSettingsRepositoryProvider),
    commitments: ref.watch(commitmentRepositoryProvider),
    scheduler: ref.watch(reminderSchedulerProvider),
    documents: ref.watch(documentRepositoryProvider),
    savings: ref.watch(savingsRepositoryProvider),
  ),
);

/// Replans (after a short pause, so a burst of changes plans once) whenever
/// commitments, their payments or the reminder settings change.
final reminderAutoSyncProvider = Provider<void>((ref) {
  final service = ref.watch(reminderServiceProvider);
  Timer? timer;
  void schedule() {
    timer?.cancel();
    timer = Timer(
      const Duration(seconds: 1),
      () => unawaited(service.replan()),
    );
  }

  ref
    ..listen(commitmentListProvider, (previous, next) => schedule())
    ..listen(reminderSettingsProvider, (previous, next) => schedule())
    ..listen(documentDeadlinesProvider, (previous, next) => schedule())
    ..listen(savingsGoalsProvider, (previous, next) => schedule())
    ..onDispose(() => timer?.cancel());
  schedule();
});

/// Starts reminders after the database is ready: keeps the plan up to date and
/// calls [open] with the notification's payload (a commitment id, or
/// [budgetsPayload] or [savingsPayload]) when one is tapped, also
/// when it started the app. Never throws.
void startReminders(Ref ref, {required void Function(String) open}) {
  try {
    ref.read(reminderAutoSyncProvider);
    final scheduler = ref.read(reminderSchedulerProvider);
    final subscription = scheduler.taps.listen(open);
    ref.onDispose(subscription.cancel);
    unawaited(
      scheduler.launchCommitmentId().then<void>((id) {
        if (id == null) return;
        // Let the first frame build so the router can take the push.
        Future<void>.delayed(const Duration(milliseconds: 300), () => open(id));
      }, onError: (Object _) {}),
    );
  } on Object {
    // Reminders are optional; the app works without them.
  }
}
