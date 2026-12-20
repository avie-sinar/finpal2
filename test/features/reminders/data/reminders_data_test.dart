import 'package:finance_planner/core/errors/result.dart';
import 'package:finance_planner/features/categories/domain/category.dart';
import 'package:finance_planner/features/commitments/data/commitment_repository.dart';
import 'package:finance_planner/features/commitments/domain/commitment_models.dart';
import 'package:finance_planner/features/commitments/domain/recurrence.dart';
import 'package:finance_planner/features/reminders/data/notification_settings_repository.dart';
import 'package:finance_planner/features/reminders/domain/reminder_models.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/test_database.dart';

void main() {
  late TestEnv env;
  late NotificationSettingsRepository settings;
  late CommitmentRepository commitments;
  final today = DateTime(2026, 12, 20);

  setUp(() async {
    env = await TestEnv.seeded();
    settings = NotificationSettingsRepository(env.db);
    commitments = CommitmentRepository(env.db, env.profiles, env.transactions);
  });

  tearDown(() => env.close());

  group('NotificationSettingsRepository', () {
    test('gives the defaults when nothing is saved', () async {
      final value = await settings.get();
      final upcoming = value.of(NotificationKind.commitmentUpcoming);
      expect(upcoming.enabled, isTrue);
      expect(upcoming.leadDays, 3);
      expect(upcoming.time, const ReminderTime(9, 0));
    });

    test('saves and reads back one kind, leaving the others', () async {
      expectOk(
        await settings.save(
          const KindSetting(
            kind: NotificationKind.commitmentDue,
            enabled: false,
            leadDays: 0,
            time: ReminderTime(18, 30),
          ),
        ),
      );
      final value = await settings.get();
      final due = value.of(NotificationKind.commitmentDue);
      expect(due.enabled, isFalse);
      expect(due.time, const ReminderTime(18, 30));
      expect(value.of(NotificationKind.commitmentUpcoming).enabled, isTrue);
    });

    test('saving again updates the same row', () async {
      for (final days in [2, 5]) {
        expectOk(
          await settings.save(
            KindSetting(
              kind: NotificationKind.commitmentUpcoming,
              enabled: true,
              leadDays: days,
              time: const ReminderTime(9, 0),
            ),
          ),
        );
      }
      final rows = await env.db
          .customSelect('SELECT COUNT(*) AS c FROM notification_settings')
          .getSingle();
      expect(rows.read<int>('c'), 1);
      expect(
        (await settings.get()).of(NotificationKind.commitmentUpcoming).leadDays,
        5,
      );
    });

    test('refuses a lead outside 0..30', () async {
      for (final days in [-1, 31]) {
        expect(
          expectErr(
            await settings.save(
              KindSetting(
                kind: NotificationKind.commitmentUpcoming,
                enabled: true,
                leadDays: days,
                time: const ReminderTime(9, 0),
              ),
            ),
          ),
          isA<ValidationFailure>(),
        );
      }
    });

    test('an unreadable stored time falls back to 09:00', () async {
      await env.db.customStatement(
        'INSERT INTO notification_settings '
        '(id, kind, enabled, lead_days, time_of_day, created_at, updated_at, rev) '
        "VALUES ('x', 'commitment_due', 1, 0, 'junk', 1, 1, 1)",
      );
      expect(
        (await settings.get()).of(NotificationKind.commitmentDue).time,
        const ReminderTime(9, 0),
      );
    });
  });

  group('reminderCandidates', () {
    Future<String> create(
      String name, {
      DateTime? start,
      String? reminderJson,
    }) async =>
        expectOk(
          await commitments.create(
            CommitmentInput(
              name: name,
              expectedAmountMinor: 10000,
              frequency: CommitmentFrequency.monthly,
              rule: RecurrenceRule.forFrequency(CommitmentFrequency.monthly),
              startDate: start ?? DateTime(2026, 12, 25),
              accountId: await env.accountId('Cash'),
              categoryId: await env.categoryId(
                'Subscriptions',
                CategoryKind.commitment,
              ),
              reminderJson: reminderJson,
            ),
            today: today,
          ),
        );

    Future<List<ReminderCandidate>> candidates() =>
        commitments.reminderCandidates(
            from: DateTime(2026, 12, 19), to: DateTime(2027, 2, 28));

    test('lists unpaid due dates in range with their commitment', () async {
      await create('Rent');
      final list = await candidates();
      expect(list.map((c) => c.dueDate), [
        DateTime(2026, 12, 25),
        DateTime(2027, 1, 25),
        DateTime(2027, 2, 25),
      ]);
      expect(list.first.commitmentName, 'Rent');
    });

    test('leaves out paid, skipped, inactive and deleted', () async {
      final paidId = await create('Paid');
      final skippedId = await create('Skipped');
      final pausedId = await create('Paused');
      final deletedId = await create('Deleted');
      final partId = await create('Part');

      Future<String> firstRow(String id) async =>
          (await commitments.get(id))!.schedules.first.id;

      expectOk(
        await commitments.markPaid(
          PaymentInput(
            scheduleId: await firstRow(paidId),
            amountMinor: 10000,
            paidOn: today,
          ),
        ),
      );
      expectOk(
          await commitments.skip(await firstRow(skippedId), skipped: true));
      expectOk(await commitments.setActive(pausedId, active: false));
      expectOk(await commitments.softDelete(deletedId));
      expectOk(
        await commitments.markPaid(
          PaymentInput(
            scheduleId: await firstRow(partId),
            amountMinor: 4000,
            paidOn: today,
          ),
        ),
      );

      final first = [
        for (final c in await candidates())
          if (c.dueDate == DateTime(2026, 12, 25)) c.commitmentName,
      ];
      // Fully paid, skipped, paused and deleted are gone; part paid stays.
      expect(first, ['Part']);
      final skippedNames = [
        for (final c in await candidates())
          if (c.commitmentName == 'Skipped') c.dueDate,
      ];
      expect(skippedNames.contains(DateTime(2026, 12, 25)), isFalse);
      expect(skippedNames, isNotEmpty); // later dates still need reminders
    });

    test('reads the per-commitment choices', () async {
      await create(
        'Quiet',
        reminderJson:
            const CommitmentReminderPrefs(enabled: false, leadDays: 2).toJson(),
      );
      final list = await candidates();
      expect(list.first.prefs.enabled, isFalse);
      expect(list.first.prefs.leadDays, 2);
    });

    test('respects the date range', () async {
      await create('Rent');
      final list = await commitments.reminderCandidates(
        from: DateTime(2027, 1, 1),
        to: DateTime(2027, 1, 31),
      );
      expect(list.map((c) => c.dueDate), [DateTime(2027, 1, 25)]);
    });
  });
}
