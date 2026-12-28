import 'package:finance_planner/features/reminders/domain/reminder_models.dart';
import 'package:finance_planner/features/reminders/domain/reminder_planner.dart';
import 'package:flutter_test/flutter_test.dart';

ReminderCandidate _candidate(
  String id,
  DateTime due, {
  String name = 'Electricity',
  CommitmentReminderPrefs prefs = const CommitmentReminderPrefs(),
}) => ReminderCandidate(
  scheduleId: id,
  commitmentId: 'c-$id',
  commitmentName: name,
  dueDate: due,
  prefs: prefs,
);

void main() {
  const planner = ReminderPlanner();
  final now = DateTime(2026, 12, 20, 8);
  final defaults = ReminderSettings.defaults();

  List<PlannedReminder> plan(
    List<ReminderCandidate> candidates, {
    ReminderSettings? settings,
    DateTime? at,
    int limit = ReminderPlanner.defaultLimit,
  }) => planner.plan(
    candidates: candidates,
    settings: settings ?? defaults,
    now: at ?? now,
    limit: limit,
  );

  group('default settings', () {
    test('three reminders per due date, at 09:00', () {
      final result = plan([_candidate('s1', DateTime(2026, 12, 25))]);
      expect(result.map((r) => r.kind), [
        NotificationKind.commitmentUpcoming,
        NotificationKind.commitmentDue,
        NotificationKind.commitmentOverdue,
      ]);
      expect(result.map((r) => r.at), [
        DateTime(2026, 12, 22, 9),
        DateTime(2026, 12, 25, 9),
        DateTime(2026, 12, 26, 9),
      ]);
      expect(result.map((r) => r.body), [
        'Due in 3 days, 25 Dec 2026',
        'Due today',
        'Overdue since 25 Dec 2026',
      ]);
      expect(result.every((r) => r.title == 'Electricity'), isTrue);
      expect(result.every((r) => r.commitmentId == 'c-s1'), isTrue);
    });

    test('text never carries an amount', () {
      final result = plan([_candidate('s1', DateTime(2026, 12, 25))]);
      for (final r in result) {
        expect(r.body, isNot(contains('RM')));
        expect(r.body, isNot(matches(RegExp(r'\d+\.\d{2}'))));
      }
    });

    test('a one day lead reads "tomorrow"', () {
      final settings = defaults.overriddenBy([
        defaults.of(NotificationKind.commitmentUpcoming).copyWith(leadDays: 1),
      ]);
      final result = plan([
        _candidate('s1', DateTime(2026, 12, 25)),
      ], settings: settings);
      expect(result.first.body, 'Due tomorrow, 25 Dec 2026');
    });

    test('month and year ends roll over', () {
      final result = plan([_candidate('s1', DateTime(2027, 1, 1))]);
      expect(result.first.at, DateTime(2026, 12, 29, 9));
      expect(result.last.at, DateTime(2027, 1, 2, 9));
    });
  });

  group('past times are left out', () {
    test('reminders at or before now are dropped', () {
      final result = plan(
        [_candidate('s1', DateTime(2026, 12, 21))],
        at: DateTime(2026, 12, 21, 9), // exactly the due-day reminder time
      );
      expect(result.map((r) => r.kind), [NotificationKind.commitmentOverdue]);
    });

    test('a due date well in the past has nothing left', () {
      expect(plan([_candidate('s1', DateTime(2026, 11, 1))]), isEmpty);
    });

    test('yesterday\'s due date still gets its overdue reminder', () {
      final result = plan([_candidate('s1', DateTime(2026, 12, 19))]);
      expect(result.single.kind, NotificationKind.commitmentOverdue);
      expect(result.single.at, DateTime(2026, 12, 20, 9));
    });
  });

  group('settings', () {
    ReminderSettings withKind(KindSetting s) => defaults.overriddenBy([s]);

    test('a disabled kind produces nothing', () {
      final result = plan(
        [_candidate('s1', DateTime(2026, 12, 25))],
        settings: withKind(
          defaults
              .of(NotificationKind.commitmentOverdue)
              .copyWith(enabled: false),
        ),
      );
      expect(result.map((r) => r.kind), [
        NotificationKind.commitmentUpcoming,
        NotificationKind.commitmentDue,
      ]);
    });

    test('lead of 0 means no early reminder', () {
      final result = plan(
        [_candidate('s1', DateTime(2026, 12, 25))],
        settings: withKind(
          defaults
              .of(NotificationKind.commitmentUpcoming)
              .copyWith(leadDays: 0),
        ),
      );
      expect(
        result.any((r) => r.kind == NotificationKind.commitmentUpcoming),
        isFalse,
      );
    });

    test('each kind uses its own time', () {
      final result = plan(
        [_candidate('s1', DateTime(2026, 12, 25))],
        settings: withKind(
          defaults
              .of(NotificationKind.commitmentDue)
              .copyWith(time: const ReminderTime(18, 30)),
        ),
      );
      final due = result.firstWhere(
        (r) => r.kind == NotificationKind.commitmentDue,
      );
      expect(due.at, DateTime(2026, 12, 25, 18, 30));
    });
  });

  group('per-commitment choices', () {
    test('a muted commitment gets nothing', () {
      final result = plan([
        _candidate(
          's1',
          DateTime(2026, 12, 25),
          prefs: const CommitmentReminderPrefs(enabled: false),
        ),
      ]);
      expect(result, isEmpty);
    });

    test('its own lead replaces the global one', () {
      final result = plan([
        _candidate(
          's1',
          DateTime(2027, 1, 5),
          prefs: const CommitmentReminderPrefs(leadDays: 7),
        ),
      ]);
      expect(result.first.at, DateTime(2026, 12, 29, 9));
      expect(result.first.body, 'Due in 7 days, 5 Jan 2027');
    });

    test('a lead longer than the time left skips the early reminder', () {
      final result = plan([
        _candidate(
          's1',
          DateTime(2026, 12, 25),
          prefs: const CommitmentReminderPrefs(leadDays: 7),
        ),
      ]);
      expect(result.first.kind, NotificationKind.commitmentDue);
    });

    test('a lead of 0 turns the early reminder off for it', () {
      final result = plan([
        _candidate(
          's1',
          DateTime(2026, 12, 25),
          prefs: const CommitmentReminderPrefs(leadDays: 0),
        ),
      ]);
      expect(result.first.kind, NotificationKind.commitmentDue);
    });

    test('the early reminder still needs the global switch on', () {
      final settings = defaults.overriddenBy([
        defaults
            .of(NotificationKind.commitmentUpcoming)
            .copyWith(enabled: false),
      ]);
      final result = plan([
        _candidate(
          's1',
          DateTime(2026, 12, 25),
          prefs: const CommitmentReminderPrefs(leadDays: 7),
        ),
      ], settings: settings);
      expect(
        result.any((r) => r.kind == NotificationKind.commitmentUpcoming),
        isFalse,
      );
    });
  });

  group('ordering and limit', () {
    test('sorted by time across commitments', () {
      final result = plan([
        _candidate('late', DateTime(2027, 1, 20), name: 'B'),
        _candidate('soon', DateTime(2026, 12, 22), name: 'A'),
      ]);
      final times = result.map((r) => r.at).toList();
      expect([...times]..sort(), times);
      expect(result.first.title, 'A');
    });

    test('only the nearest reminders are kept', () {
      final candidates = [
        for (var i = 0; i < 30; i++)
          _candidate('s$i', DateTime(2026, 12, 25).add(Duration(days: i))),
      ];
      final all = plan(candidates, limit: 1000);
      final limited = plan(candidates, limit: 10);
      expect(limited, hasLength(10));
      expect(limited.map((r) => r.id), all.take(10).map((r) => r.id));
    });

    test('the default limit stays under the iOS cap of 64', () {
      expect(ReminderPlanner.defaultLimit, lessThan(64));
      final candidates = [
        for (var i = 0; i < 100; i++)
          _candidate('s$i', DateTime(2026, 12, 25).add(Duration(days: i))),
      ];
      expect(plan(candidates), hasLength(ReminderPlanner.defaultLimit));
    });
  });

  group('reminderId', () {
    test('is stable and positive', () {
      final a = reminderId('row-1', NotificationKind.commitmentDue);
      expect(a, reminderId('row-1', NotificationKind.commitmentDue));
      expect(a, greaterThan(0));
      expect(a, lessThan(0x80000000));
    });

    test('differs by row and by kind', () {
      final ids = {
        for (var i = 0; i < 500; i++)
          for (final kind in NotificationKind.commitmentKinds)
            reminderId('schedule-$i', kind),
      };
      expect(ids, hasLength(1500));
    });
  });

  group('document deadlines', () {
    final deadline = DocumentDeadlineCandidate(
      documentId: 'doc-1',
      title: 'Gadget Shop',
      isWarranty: true,
      date: DateTime(2027, 3, 12),
    );
    final now = DateTime(2027, 1, 1, 8);

    test('one reminder, lead days before, opening the document', () {
      final result = const ReminderPlanner().plan(
        candidates: const [],
        documentDeadlines: [deadline],
        settings: ReminderSettings.defaults(),
        now: now,
      );
      final reminder = result.single;
      expect(reminder.at, DateTime(2027, 3, 5, 9));
      expect(reminder.title, 'Gadget Shop');
      expect(reminder.body, startsWith('Warranty ends in 7 days'));
      expect(reminder.notificationPayload, 'document:doc-1');
      expect(reminder.kind, NotificationKind.documentExpiry);
    });

    test('a return deadline says so, and lead 1 says tomorrow', () {
      final defaults = ReminderSettings.defaults();
      final result = const ReminderPlanner().plan(
        candidates: const [],
        documentDeadlines: [
          DocumentDeadlineCandidate(
            documentId: 'doc-2',
            title: 'Shop',
            isWarranty: false,
            date: DateTime(2027, 3, 12),
          ),
        ],
        settings: defaults.overriddenBy([
          defaults.of(NotificationKind.documentExpiry).copyWith(leadDays: 1),
        ]),
        now: now,
      );
      expect(result.single.body, startsWith('Return by tomorrow'));
    });

    test('warranty and return of one document get different ids', () {
      final result = const ReminderPlanner().plan(
        candidates: const [],
        documentDeadlines: [
          deadline,
          DocumentDeadlineCandidate(
            documentId: 'doc-1',
            title: 'Gadget Shop',
            isWarranty: false,
            date: DateTime(2027, 3, 12),
          ),
        ],
        settings: ReminderSettings.defaults(),
        now: now,
      );
      expect(result.map((r) => r.id).toSet(), hasLength(2));
    });

    test('a past reminder time and a disabled kind plan nothing', () {
      final defaults = ReminderSettings.defaults();
      expect(
        const ReminderPlanner().plan(
          candidates: const [],
          documentDeadlines: [deadline],
          settings: defaults,
          now: DateTime(2027, 3, 6),
        ),
        isEmpty,
      );
      expect(
        const ReminderPlanner().plan(
          candidates: const [],
          documentDeadlines: [deadline],
          settings: defaults.overriddenBy([
            defaults
                .of(NotificationKind.documentExpiry)
                .copyWith(enabled: false),
          ]),
          now: now,
        ),
        isEmpty,
      );
    });
  });

  group('CommitmentReminderPrefs', () {
    test('no value means the defaults and stores nothing', () {
      final prefs = CommitmentReminderPrefs.fromJson(null);
      expect(prefs.enabled, isTrue);
      expect(prefs.leadDays, isNull);
      expect(prefs.toJson(), isNull);
    });

    test('round trips', () {
      const prefs = CommitmentReminderPrefs(enabled: false, leadDays: 5);
      final again = CommitmentReminderPrefs.fromJson(prefs.toJson());
      expect(again.enabled, isFalse);
      expect(again.leadDays, 5);
    });

    test('damaged values fall back to the defaults', () {
      for (final bad in [
        'not json',
        '[]',
        '{"enabled":"yes","leadDays":-2}',
        '{"leadDays":99}',
        '',
      ]) {
        final prefs = CommitmentReminderPrefs.fromJson(bad);
        expect(prefs.enabled, isTrue, reason: bad);
        expect(prefs.leadDays, isNull, reason: bad);
      }
    });
  });

  group('ReminderTime', () {
    test('parses and formats', () {
      expect(ReminderTime.parse('09:00'), const ReminderTime(9, 0));
      expect(ReminderTime.parse('7:05').format(), '07:05');
    });

    test('rejects nonsense', () {
      for (final bad in ['24:00', '12:60', 'noon', '9', '']) {
        expect(() => ReminderTime.parse(bad), throwsFormatException);
      }
    });
  });

  group('savings top-up', () {
    List<PlannedReminder> topups(
      SavingsReminderInfo? info, {
      ReminderSettings? settings,
      DateTime? at,
    }) => [
      for (final r in planner.plan(
        candidates: const [],
        savings: info,
        settings: settings ?? defaults,
        now: at ?? now,
      ))
        if (r.kind == NotificationKind.savingsTopup) r,
    ];

    test('is planned for the coming months on the chosen day', () {
      final result = topups(const SavingsReminderInfo(openGoals: 2));
      expect(result.map((r) => r.at), [
        DateTime(2027, 1, 1, 9),
        DateTime(2027, 2, 1, 9),
      ]);
      expect(result.first.body, 'Time to add to your 2 goals');
      expect(result.first.notificationPayload, savingsPayload);
    });

    test('names the goal when there is only one', () {
      final result = topups(
        const SavingsReminderInfo(openGoals: 1, onlyGoalName: 'Holiday'),
      );
      expect(result.first.body, 'Time to add to Holiday');
    });

    test('uses the day and time from the settings', () {
      final settings = defaults.overriddenBy([
        defaults
            .of(NotificationKind.savingsTopup)
            .copyWith(leadDays: 25, time: const ReminderTime(18, 30)),
      ]);
      final result = topups(
        const SavingsReminderInfo(openGoals: 1),
        settings: settings,
      );
      expect(result.first.at, DateTime(2026, 12, 25, 18, 30));
    });

    test('is not planned without goals, or when switched off', () {
      expect(topups(const SavingsReminderInfo(openGoals: 0)), isEmpty);
      expect(topups(null), isEmpty);
      final off = defaults.overriddenBy([
        defaults.of(NotificationKind.savingsTopup).copyWith(enabled: false),
      ]);
      expect(
        topups(const SavingsReminderInfo(openGoals: 1), settings: off),
        isEmpty,
      );
    });

    test('never contains an amount', () {
      final result = topups(const SavingsReminderInfo(openGoals: 3));
      for (final r in result) {
        expect(r.body, isNot(contains('RM')));
      }
    });
  });
}
