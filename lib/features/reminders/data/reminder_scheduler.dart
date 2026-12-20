import 'dart:async';

import 'package:finance_planner/features/reminders/domain/reminder_models.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:timezone/timezone.dart' as tz;

/// Hands planned reminders to the operating system. An interface so the rest
/// of the app, and its tests, never touch the plugin.
abstract interface class ReminderScheduler {
  /// Makes the system's pending reminders exactly [reminders]: new ones are
  /// added, changed ones replaced, and any other pending one removed.
  Future<void> replaceAll(List<PlannedReminder> reminders);

  /// Whether the user has allowed notifications for this app.
  Future<bool> notificationsAllowed();

  /// Asks the system for permission; returns whether it is now allowed.
  Future<bool> requestPermission();

  /// Commitment ids of notifications tapped while the app is running.
  Stream<String> get taps;

  /// The commitment id of the notification that started the app, if any.
  Future<String?> launchCommitmentId();
}

/// [ReminderScheduler] over `flutter_local_notifications` (Android first).
///
/// Reminders are one-off and use inexact alarms, so no exact-alarm permission
/// is needed; a 09:00 bill reminder may arrive a few minutes late. Times are
/// passed to the plugin as absolute instants (UTC), computed from the
/// device's local time when planning, so no time zone database is needed.
/// The plan is rebuilt at every app start, which keeps it right after a time
/// zone or daylight-saving change.
class LocalNotificationScheduler implements ReminderScheduler {
  LocalNotificationScheduler();

  static const _channelId = 'commitment_reminders';

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  final StreamController<String> _taps = StreamController<String>.broadcast();
  Future<void>? _initialised;

  static const NotificationDetails _details = NotificationDetails(
    android: AndroidNotificationDetails(
      _channelId,
      'Commitment reminders',
      channelDescription:
          'Reminders before and on the due dates of your commitments',
      importance: Importance.high,
      priority: Priority.high,
    ),
  );

  Future<void> _init() => _initialised ??= _plugin.initialize(
        settings: const InitializationSettings(
          android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        ),
        onDidReceiveNotificationResponse: (response) {
          final payload = response.payload;
          if (payload != null && payload.isNotEmpty) _taps.add(payload);
        },
      );

  AndroidFlutterLocalNotificationsPlugin? get _android =>
      _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();

  @override
  Stream<String> get taps => _taps.stream;

  @override
  Future<void> replaceAll(List<PlannedReminder> reminders) async {
    await _init();
    final wanted = {for (final r in reminders) r.id};
    final pending = await _plugin.pendingNotificationRequests();
    for (final request in pending) {
      if (!wanted.contains(request.id)) {
        await _plugin.cancel(id: request.id);
      }
    }
    for (final reminder in reminders) {
      await _plugin.zonedSchedule(
        id: reminder.id,
        title: reminder.title,
        body: reminder.body,
        scheduledDate: tz.TZDateTime.from(reminder.at.toUtc(), tz.UTC),
        notificationDetails: _details,
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        payload: reminder.commitmentId,
      );
    }
  }

  @override
  Future<bool> notificationsAllowed() async {
    await _init();
    return await _android?.areNotificationsEnabled() ?? false;
  }

  @override
  Future<bool> requestPermission() async {
    await _init();
    return await _android?.requestNotificationsPermission() ?? false;
  }

  @override
  Future<String?> launchCommitmentId() async {
    await _init();
    final details = await _plugin.getNotificationAppLaunchDetails();
    if (details?.didNotificationLaunchApp ?? false) {
      return details?.notificationResponse?.payload;
    }
    return null;
  }
}

final reminderSchedulerProvider = Provider<ReminderScheduler>(
  (ref) => LocalNotificationScheduler(),
);
