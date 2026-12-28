import 'dart:convert';

/// The kinds of reminder this app can send. The names match
/// `notification_settings.kind`.
enum NotificationKind {
  commitmentUpcoming('commitment_upcoming', 'Before a due date'),
  commitmentDue('commitment_due', 'On the due date'),
  commitmentOverdue('commitment_overdue', 'When it becomes overdue'),
  budgetNearLimit('budget_near_limit', 'A budget is nearly used up'),
  budgetExceeded('budget_exceeded', 'A budget is exceeded'),
  documentExpiry('document_expiry', 'Warranty and return deadlines'),
  savingsTopup('savings_topup', 'Monthly savings top-up');

  const NotificationKind(this.dbName, this.label);
  final String dbName;
  final String label;

  /// The kinds planned ahead from commitment due dates, in display order.
  static const List<NotificationKind> commitmentKinds = [
    commitmentUpcoming,
    commitmentDue,
    commitmentOverdue,
  ];

  /// The kinds raised when spending crosses a budget line.
  static const List<NotificationKind> budgetKinds = [
    budgetNearLimit,
    budgetExceeded,
  ];

  /// Whether the kind is planned some days before a date, with a setting
  /// for how many.
  bool get hasLeadDays => this == commitmentUpcoming || this == documentExpiry;

  /// Whether the kind is sent on one day of each month. The day is kept in
  /// the setting's `leadDays` (1 to 28), so no extra column is needed.
  bool get hasDayOfMonth => this == savingsTopup;

  static NotificationKind? fromDb(String name) {
    for (final kind in values) {
      if (kind.dbName == name) return kind;
    }
    return null;
  }
}

/// The payload of a budget notification; tapping it opens the budgets.
/// (Commitment notifications carry the commitment id, which is never this.)
const String budgetsPayload = 'budgets';

/// The payload of a savings notification; tapping it opens the goals.
const String savingsPayload = 'savings';

/// What the savings top-up reminder needs to know: the goals still being
/// saved for (not reached, not archived).
class SavingsReminderInfo {
  const SavingsReminderInfo({required this.openGoals, this.onlyGoalName});

  final int openGoals;

  /// The goal's name when there is exactly one.
  final String? onlyGoalName;
}

/// A local time of day, stored as `HH:mm`.
class ReminderTime {
  const ReminderTime(this.hour, this.minute)
    : assert(hour >= 0 && hour < 24, 'hour must be 0..23'),
      assert(minute >= 0 && minute < 60, 'minute must be 0..59');

  /// Reads `HH:mm`; throws [FormatException] for anything else.
  factory ReminderTime.parse(String text) {
    final match = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(text.trim());
    if (match == null) throw FormatException('Not a time of day', text);
    final hour = int.parse(match.group(1)!);
    final minute = int.parse(match.group(2)!);
    if (hour > 23 || minute > 59) throw FormatException('Not a time', text);
    return ReminderTime(hour, minute);
  }

  final int hour;
  final int minute;

  /// `09:00`
  String format() =>
      '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}';

  @override
  bool operator ==(Object other) =>
      other is ReminderTime && other.hour == hour && other.minute == minute;

  @override
  int get hashCode => Object.hash(hour, minute);
}

/// How one kind of reminder is delivered.
class KindSetting {
  const KindSetting({
    required this.kind,
    required this.enabled,
    required this.leadDays,
    required this.time,
  });

  final NotificationKind kind;
  final bool enabled;

  /// Days before the date. Used only by kinds with
  /// [NotificationKind.hasLeadDays]; 0 means no early reminder.
  final int leadDays;
  final ReminderTime time;

  KindSetting copyWith({bool? enabled, int? leadDays, ReminderTime? time}) =>
      KindSetting(
        kind: kind,
        enabled: enabled ?? this.enabled,
        leadDays: leadDays ?? this.leadDays,
        time: time ?? this.time,
      );
}

/// The user's reminder settings, with a default for every kind.
class ReminderSettings {
  const ReminderSettings(this._byKind);

  /// Commitments: 3 days before, on the day and the day after, all at 09:00.
  /// Budget alerts are on; they are shown when spending crosses a line, so
  /// their time is unused.
  factory ReminderSettings.defaults() => ReminderSettings({
    NotificationKind.commitmentUpcoming: const KindSetting(
      kind: NotificationKind.commitmentUpcoming,
      enabled: true,
      leadDays: 3,
      time: ReminderTime(9, 0),
    ),
    NotificationKind.commitmentDue: const KindSetting(
      kind: NotificationKind.commitmentDue,
      enabled: true,
      leadDays: 0,
      time: ReminderTime(9, 0),
    ),
    NotificationKind.commitmentOverdue: const KindSetting(
      kind: NotificationKind.commitmentOverdue,
      enabled: true,
      leadDays: 0,
      time: ReminderTime(9, 0),
    ),
    NotificationKind.documentExpiry: const KindSetting(
      kind: NotificationKind.documentExpiry,
      enabled: true,
      leadDays: 7,
      time: ReminderTime(9, 0),
    ),
    NotificationKind.savingsTopup: const KindSetting(
      kind: NotificationKind.savingsTopup,
      enabled: true,
      leadDays: 1,
      time: ReminderTime(9, 0),
    ),
    NotificationKind.budgetNearLimit: const KindSetting(
      kind: NotificationKind.budgetNearLimit,
      enabled: true,
      leadDays: 0,
      time: ReminderTime(9, 0),
    ),
    NotificationKind.budgetExceeded: const KindSetting(
      kind: NotificationKind.budgetExceeded,
      enabled: true,
      leadDays: 0,
      time: ReminderTime(9, 0),
    ),
  });

  final Map<NotificationKind, KindSetting> _byKind;

  KindSetting of(NotificationKind kind) => _byKind[kind]!;

  /// Settings with [saved] replacing the defaults for their kinds.
  ReminderSettings overriddenBy(Iterable<KindSetting> saved) {
    final merged = {..._byKind};
    for (final setting in saved) {
      merged[setting.kind] = setting;
    }
    return ReminderSettings(merged);
  }
}

/// Per-commitment reminder choices, stored in `commitments.reminder_json`.
///
/// No stored value means the defaults: reminders on, using the global lead.
class CommitmentReminderPrefs {
  const CommitmentReminderPrefs({this.enabled = true, this.leadDays});

  /// Reads the stored JSON. Anything missing or unreadable gives the
  /// defaults, so a damaged value can never stop a commitment from loading.
  factory CommitmentReminderPrefs.fromJson(String? json) {
    if (json == null || json.trim().isEmpty) {
      return const CommitmentReminderPrefs();
    }
    try {
      final data = jsonDecode(json);
      if (data is! Map<String, Object?>) return const CommitmentReminderPrefs();
      final enabled = data['enabled'];
      final lead = data['leadDays'];
      return CommitmentReminderPrefs(
        enabled: enabled is bool ? enabled : true,
        leadDays: lead is int && lead >= 0 && lead <= maxLeadDays ? lead : null,
      );
    } on FormatException {
      return const CommitmentReminderPrefs();
    }
  }

  static const int maxLeadDays = 30;

  final bool enabled;

  /// Overrides the global "days before" for this commitment.
  final int? leadDays;

  bool get isDefault => enabled && leadDays == null;

  /// The value to store: null when everything is at the defaults.
  String? toJson() => isDefault
      ? null
      : jsonEncode({
          'enabled': enabled,
          if (leadDays != null) 'leadDays': leadDays,
        });
}

/// One unpaid, unskipped due date of an active commitment.
class ReminderCandidate {
  const ReminderCandidate({
    required this.scheduleId,
    required this.commitmentId,
    required this.commitmentName,
    required this.dueDate,
    this.prefs = const CommitmentReminderPrefs(),
  });

  final String scheduleId;
  final String commitmentId;
  final String commitmentName;
  final DateTime dueDate;
  final CommitmentReminderPrefs prefs;
}

/// A warranty or return-by date a reminder can be planned for.
class DocumentDeadlineCandidate {
  const DocumentDeadlineCandidate({
    required this.documentId,
    required this.title,
    required this.isWarranty,
    required this.date,
  });

  final String documentId;

  /// The merchant, or the kind of document when there is none.
  final String title;

  /// True for a warranty, false for a return deadline.
  final bool isWarranty;
  final DateTime date;
}

/// The payload of a document notification; tapping it opens the document.
const String documentPayloadPrefix = 'document:';

/// A notification to hand to the operating system.
///
/// The text carries the commitment name and a date only. Amounts are never
/// put in a notification, since it can show on a locked screen.
class PlannedReminder {
  const PlannedReminder({
    required this.id,
    required this.at,
    required this.title,
    required this.body,
    required this.commitmentId,
    required this.scheduleId,
    required this.kind,
    this.payload,
  });

  /// What tapping the notification opens; the commitment by default.
  final String? payload;

  String get notificationPayload => payload ?? commitmentId;

  /// A stable id for this schedule row and kind, so replanning replaces the
  /// same notification instead of adding another.
  final int id;

  /// Local wall-clock time; the scheduler pairs it with the device zone.
  final DateTime at;
  final String title;
  final String body;
  final String commitmentId;
  final String scheduleId;
  final NotificationKind kind;
}
